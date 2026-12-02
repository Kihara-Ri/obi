"""Loopback MCP OAuth client and fixed-sample server for integration tests."""
from contextlib import closing
from http.client import HTTPConnection
from http.server import ThreadingHTTPServer
import json
from pathlib import Path
import tempfile
import threading
from urllib.parse import parse_qs, urlencode, urlsplit

from app import build
from auth_fixture import current_code, enroll_test_owner
from server import make_handler
from server.oauth_protocol import code_challenge
from tools.seed_samples import seed_listing_photos

VERIFY = 'v' * 48
CALLBACK = 'http://127.0.0.1:51789/callback'
INVENTORY = 'inventory:read'


class OAuthFixture:
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.ids = seed_listing_photos(self.root, copy_key='wywh')
        self.svc = build(self.root)
        enroll_test_owner(self.svc.auth)
        self.now = int(self.svc.oauth.clock())
        self.svc.oauth.clock = lambda: self.now
        server = ThreadingHTTPServer(('127.0.0.1', 0), make_handler(self.svc))
        threading.Thread(target=server.serve_forever, kwargs={'poll_interval': .04}, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.port = server.server_port
        self.origin = f'http://127.0.0.1:{self.port}'
        self.resource = self.origin + '/mcp'
        self.cookie = self.http('/api/login', {'code': current_code()})[2]['Set-Cookie'].split(';')[0]
        self.client = self.register()

    def http(self, path, body=None, *, auth=None, owner=False, origin=None, form=False, host=None):
        headers = {'Content-Type': 'application/x-www-form-urlencoded' if form else 'application/json'}
        if auth: headers['Authorization'] = auth
        if owner: headers['Cookie'] = self.cookie
        if origin: headers['Origin'] = origin
        if host: headers['Host'] = host
        with closing(HTTPConnection('127.0.0.1', self.port, timeout=5)) as conn:
            data = (urlencode(body) if form else json.dumps(body)) if body is not None else None
            conn.request('GET' if data is None else 'POST', path, data, headers)
            r = conn.getresponse()
            buf = r.read()
            return r.status, json.loads(buf) if buf and r.headers.get_content_type() == 'application/json' else buf, dict(r.getheaders())

    def register(self, **kwargs):
        status, data, _ = self.http('/oauth/register', {'redirect_uris': [CALLBACK], 'application_type': 'native',
            'token_endpoint_auth_method': 'none', 'grant_types': ['authorization_code', 'refresh_token'],
            'client_name': 'Sample MCP client', 'client_purpose': '库存核对', **kwargs})
        self.assertEqual(status, 201, data)
        return data['client_id']

    def start(self, scopes=INVENTORY, **kwargs):
        return self.http('/oauth/authorize?' + urlencode({
            'client_id': self.client, 'redirect_uri': CALLBACK, 'scope': scopes, 'response_type': 'code',
            'state': 'fixture-state', 'resource': self.resource, 'code_challenge': code_challenge(VERIFY),
            'code_challenge_method': 'S256', **kwargs}))

    def approval(self, scopes=INVENTORY, decision='remember', **kwargs):
        status, _, headers = self.start(scopes, **kwargs)
        self.assertEqual(status, 303)
        handle = headers['Location'].split('#request=')[1]
        status, detail, _ = self.http('/api/oauth/consent?request=' + handle, owner=True)
        self.assertEqual(status, 200, detail)
        self.assertEqual({s['id'] for s in detail['scopes']}, set(scopes.split()))
        status, data, _ = self.http('/api/oauth/consent', {'request': handle, 'csrf': detail['csrf'],
                                         'decision': decision}, owner=True, origin=self.origin)
        self.assertEqual(status, 200, data)
        result = parse_qs(urlsplit(data['redirect']).query)
        self.assertEqual((result['iss'], result['state']), ([self.origin], ['fixture-state']))
        return result

    def exchange(self, code, **kwargs):
        return self.http('/oauth/token', {'grant_type': 'authorization_code', 'client_id': self.client,
            'redirect_uri': CALLBACK, 'code': code, 'code_verifier': VERIFY, 'resource': self.resource, **kwargs}, form=True)

    def refresh(self, token, **kwargs):
        return self.http('/oauth/token', {'grant_type': 'refresh_token', 'client_id': self.client,
            'refresh_token': token, 'resource': self.resource, **kwargs}, form=True)

    def mcp(self, token=None, method='tools/list', **params):
        return self.http('/mcp', {'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params},
                         auth='Bearer ' + token if token else None)
