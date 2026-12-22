"""MCP 测试的共用夹具：示例数据目录、本地服务、按权限签发兼容令牌、JSON-RPC 调用。"""
from contextlib import closing, redirect_stdout
from http.client import HTTPConnection
from http.server import ThreadingHTTPServer
import io
import json
from pathlib import Path
import tempfile
import threading
import unittest

from app import build
from quiesce_fixture import quiesce
from server import make_handler
from server import client_admin
from tools.seed_samples import seed_listing_photos

ALL = ['listing:read', 'listing:sync', 'trading:write', 'collection:read', 'insight:read']


class McpCase(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.ids = seed_listing_photos(self.root)
        self.server = ThreadingHTTPServer(('127.0.0.1', 0), make_handler(build(self.root)))
        self.addCleanup(quiesce, self.server.RequestHandlerClass.services)
        threading.Thread(target=self.server.serve_forever, kwargs={'poll_interval': 0.04}, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        self.next_id = 0

    def enable_reviews(self):
        from auth_fixture import current_code, enroll_test_owner
        enroll_test_owner(self.server.RequestHandlerClass.services.auth)
        status, _, headers = self.http('POST', '/api/login', {'code': current_code()})
        self.assertEqual(status, 200)
        self.owner = {'Cookie': headers['Set-Cookie'].split(';')[0]}

    def approve(self, plan):
        refs = self.server.RequestHandlerClass.services.operation_refs
        review = refs.rows[plan]['review']
        status, _, _ = self.http('POST', '/api/clients/review', dict(id=review['id'], decision='allow'), headers=self.owner)
        self.assertEqual(status, 200)

    def complete(self, *ids):
        """示例副本缺必填资料；补齐后才能像编辑表单那样保存。"""
        store = self.server.RequestHandlerClass.services.store
        for rid in ids:
            with closing(store.connect()) as db:
                old = store.get(db, 'records', rid)
            info = {**(old.get('releaseInfo') or {}), 'manualRelease': '1', 'format': 'CD', 'country': 'JP', 'packaging': 'Jewel Case'}
            store.save(dict(id=rid, revision=old['revision'], releaseInfo=info, obi='无侧标'))

    def token(self, name, *scopes):
        out = io.StringIO()
        with redirect_stdout(out):
            client_admin.main(['--data-dir', str(self.root), 'add', name, *[a for s in scopes for a in ('--scope', s)]])
        return out.getvalue().strip().splitlines()[-1]

    def http(self, method, path, body=None, token=None, headers=None):
        sent = {'Content-Type': 'application/json', **({'Authorization': 'Bearer ' + token} if token else {}),
                **(headers or {})}
        with closing(HTTPConnection('127.0.0.1', self.server.server_port, timeout=5)) as conn:
            conn.request(method, path, None if body is None else json.dumps(body), sent)
            response = conn.getresponse()
            return response.status, response.read(), dict(response.getheaders())

    def rpc(self, token, method, params=None, **headers):
        self.next_id += 1
        status, raw, _ = self.http('POST', '/mcp', {'jsonrpc': '2.0', 'id': self.next_id, 'method': method,
                                                    'params': params or {}}, token, headers)
        self.assertEqual(status, 200, raw[:300])
        reply = json.loads(raw)
        self.assertEqual(reply['id'], self.next_id)
        return reply

    def call(self, token, name, arguments):
        result = self.rpc(token, 'tools/call', {'name': name, 'arguments': arguments})['result']
        return result, json.loads(result['content'][0]['text'])   # 出错时是 {code, message, retryable, hint, …}
