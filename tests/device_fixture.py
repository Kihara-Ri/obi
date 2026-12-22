"""Run the actual HTTP request pipeline over memory streams, with an isolated enrolled owner."""
import io
import json
import tempfile
from http.client import HTTPConnection, HTTPResponse
from pathlib import Path
from types import SimpleNamespace
from urllib.parse import urlencode

from app import build
from auth_fixture import current_code, enroll_test_owner
from quiesce_fixture import quiesce
from server import make_handler
from tools.obi_device import Client
from tools.seed_samples import seed


class Wire:
    def __init__(self, raw):
        self.raw = raw
        self.output = io.BytesIO()

    def makefile(self, *args):
        return io.BytesIO(self.raw)

    def sendall(self, buf):
        self.output.write(buf)

    def close(self):
        pass

    def settimeout(self, value):
        pass


class DeviceFixture:
    origin = 'https://example.test'

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        seed(self.root)
        self.svc = build(self.root, public_origin=self.origin)
        self.addCleanup(quiesce, self.svc)
        enroll_test_owner(self.svc.auth)
        self.now = int(self.svc.oauth.clock())
        self.svc.oauth.clock = lambda: self.now
        self.handler = make_handler(self.svc)
        self.handler.log_message = lambda *_: None
        self.cookie = self.http('/api/login', {'code': current_code()})[2]['Set-Cookie'].split(';')[0]
        self.mac = Client(self.origin)
        self.mac.folder = self.root / 'mac'
        self.mac.file = self.mac.folder / self.mac.file.name
        self.params = self.mac.params

    def http(self, path, data=None, *, cookie='', origin='', bearer='', form=False):
        headers = {'Host': 'example.test', 'Connection': 'close'}
        if origin:
            headers['Origin'] = origin
        if cookie:
            headers['Cookie'] = cookie
        if bearer:
            headers['Authorization'] = 'Bearer ' + bearer
        body = b''
        if data is not None:
            headers['Content-Type'] = 'application/x-www-form-urlencoded' if form else 'application/json'
            body = (urlencode(data) if form else json.dumps(data)).encode()
            headers['Content-Length'] = str(len(body))
        method = 'GET' if data is None else 'POST'
        raw = [f'{method} {path} HTTP/1.1'] + [f'{k}: {v}' for k, v in headers.items()]
        wire = Wire(('\r\n'.join(raw) + '\r\n\r\n').encode() + body)
        self.handler(wire, ('127.0.0.1', 12345), SimpleNamespace(server_port=443))
        response = HTTPResponse(Wire(wire.output.getvalue()))
        response.begin()
        buf = response.read()
        return response.status, json.loads(buf) if buf else {}, response.headers

    def sample_catalog(self):
        from unittest.mock import Mock
        from tools.seed_samples import wanted_group
        self.svc.covers = None
        self.svc.releases.discogs = None
        self.svc.releases._mb_json = Mock(return_value={'release-groups': [wanted_group()]})

    def connection(self, host, timeout):
        # Only replace TLS and TCP. Exercise the Mac's HTTP encoding and response parsing.
        self.assertEqual(host, 'example.test')
        fixture = self

        class Connection(HTTPConnection):
            def connect(self):
                self.sock = Wire(b'')

            def getresponse(self):
                wire = Wire(self.sock.output.getvalue())
                fixture.handler(wire, ('127.0.0.1', 12345), SimpleNamespace(server_port=443))
                self.sock.raw = wire.output.getvalue()
                return super().getresponse()

        return Connection(host, timeout=timeout)

    def start(self):
        status, reply, headers = self.http('/oauth/device/start', dict(self.params, scope=self.mac.scope), form=True)
        self.assertEqual(status, 200)
        self.assertEqual(headers['Cache-Control'], 'no-store')
        link = reply['verification_uri_complete']
        self.assertTrue(link.startswith(self.origin + '/oauth/consent#device='))
        self.assertNotIn(reply['device_code'], link)
        self.handle = link.split('=')[1]
        self.poll_data = dict(self.params, device_code=reply['device_code'])
        return reply

    def phone(self, **args):
        return self.http('/api/oauth/device', dict(request=self.handle, **args), cookie=self.cookie, origin=self.origin)

    def decide(self, choice):
        detail = self.phone()[1]
        self.assertEqual(self.phone(decision=choice, csrf=detail['csrf'])[0], 200)
        return detail

    def poll(self, **args):
        return self.http('/oauth/device/poll', dict(self.poll_data, **args), form=True)[1]
