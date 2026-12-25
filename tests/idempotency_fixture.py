"""幂等契约测试共用的内存 HTTP 连接、真实会话与临时账本。"""
import io
import json
import tempfile
import unittest
from http.client import HTTPResponse
from pathlib import Path
from types import SimpleNamespace
from uuid import uuid4

from security import Auth
from server import Services, make_handler
from storage import Store
from tests.auth_fixture import current_code, enroll_test_owner
from tests.record_fixture import complete
from tools.seed_samples import RECORDS

RECORD = '/api/records'
SAMPLE = dict(RECORDS)


class IdempotencyFixture(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.store = Store(self.root / 'albums.sqlite3')
        self.auth = Auth(self.root / 'auth.sqlite3')
        enroll_test_owner(self.auth)
        self.cookie = 'album_session=' + self.auth.login(current_code())
        self.handler = make_handler(Services(store=self.store, auth=self.auth))
        self.copy = complete(SAMPLE['ex-all-time'])

    def post(self, path, data, key=None, *, authenticated=True, headers=None):
        extra = headers or {}
        payload = data if isinstance(data, bytes) else json.dumps(data).encode()
        headers = [f'POST {path} HTTP/1.1', 'Host: 127.0.0.1:8791',
                   'Content-Type: application/json', f'Content-Length: {len(payload)}']
        if authenticated:
            headers.append('Cookie: ' + self.cookie)
        if key is not None:
            headers.append('idempotency-key: ' + key)
        headers += [f'{name}: {value}' for name, value in extra.items()]
        # 和 test_web_app 一样使用真实 Services 与 HTTP handler，内存流替代监听端口。
        h = self.handler.__new__(self.handler)
        h.server = SimpleNamespace(server_port=8791)
        h.client_address = ('127.0.0.1', 0)
        h.rfile = io.BytesIO(('\r\n'.join(headers) + '\r\n\r\n').encode() + payload)
        h.wfile = io.BytesIO()
        h.handle_one_request()
        h.wfile.seek(0)
        with HTTPResponse(SimpleNamespace(makefile=lambda _: h.wfile)) as response:
            response.begin()
            return response.status, response.headers, response.read()

    def assert_replays(self, path, body, key=None):
        key = key or str(uuid4())
        first = self.post(path, body, key)
        self.assertEqual(first[0], 200, first[2])
        self.assertNotIn('Idempotent-Replay', first[1])
        second = self.post(path, body, key.upper())
        self.assertEqual((second[0], second[2]), (first[0], first[2]))
        self.assertEqual(second[1]['Idempotent-Replay'], 'true')
        return json.loads(first[2])
