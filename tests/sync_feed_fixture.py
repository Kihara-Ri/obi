"""用临时账本和内存 HTTP 验证同步路由与客户端拼装。"""
import gzip
import json
import unittest
from contextlib import closing
from http.client import HTTPResponse
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace

from server import Services, make_handler
from server.sync.sync_feed import TABLES
from storage import Store
from tests.test_ledger import FakeRates
from tests.test_state_sync import apply_table

PATH = '/api/sync/changes'
DAY = '2026-09-07'


def apply_changes(base, reply):
    return {table: apply_table([] if reply['reset'] else base[table], {
        'put': reply['put'][table], 'drop': reply['drop'][table],
        **({'order': reply['order'][table]} if table in reply.get('order', {}) else {}),
    }) for table in TABLES}


class HttpExchange:
    """在内存中交换 HTTP 字节，照常走请求守卫、路由、压缩和条件响应。"""
    def __init__(self, request):
        self.request, self.response = BytesIO(request), BytesIO()

    def makefile(self, *_): return self.request
    def sendall(self, data): self.response.write(data)
    def settimeout(self, _): pass


class SyncFeedTestCase(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.rates = FakeRates({})
        self.store = Store(self.root / 'albums.sqlite3', self.rates)
        self.svc = Services(store=self.store)

    def get(self, path, **headers):
        raw = f'GET {path} HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\nAccept-Encoding: gzip\r\n'
        raw += ''.join(f'{key}: {value}\r\n' for key, value in headers.items()) + '\r\n'
        exchange = HttpExchange(raw.encode())
        make_handler(self.svc)(exchange, ('127.0.0.1', 0), SimpleNamespace(server_port=80))
        exchange.response.seek(0)
        with closing(HTTPResponse(HttpExchange(exchange.response.read()))) as result:
            result.begin()
            body = result.read()
            if result.getheader('Content-Encoding') == 'gzip':
                body = gzip.decompress(body)
            return result.status, result.headers, body

    def pull(self, since=None, **headers):
        status, _, raw = self.get(PATH if since is None else f'{PATH}?since={since}', **headers)
        self.assertEqual(status, 200)
        return json.loads(raw)

    def buy(self, title, **kw):
        return self.store.save({'title': title, 'artist': '艺人', 'date': DAY,
                                'price': '2000', 'currency': 'JPY', **kw})['ids'][0]
