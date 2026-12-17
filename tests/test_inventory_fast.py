"""国内盘点一次读取、分页与本地只读连接恢复。"""
import gzip
import json
from unittest.mock import patch, MagicMock
from unittest import TestCase
from domain import ModuleDisabledError
from tools import obi_device
from mcp_fixture import McpCase

NAME = 'list_domestic_inventory'


class InventoryTests(McpCase):
    def test_snapshot_and_summary(self):
        store = self.server.RequestHandlerClass.services.store
        for scopes in [(), ('listing:read', 'listing:sync')]:
            token = self.token('test'+str(len(scopes)), 'inventory:read', *scopes)
            expected = self.call(token, 'get_xianyu_sync_status', {})[1]
            with patch.object(store, 'rows', wraps=store.rows) as rows:
                full = self.call(token, NAME, {})[1]
                self.assertEqual(rows.call_count, 1)
            self.assertEqual(full['xianyuSync'], expected)
            small = self.call(token, NAME, {'summaryOnly': True})[1]
            self.assertEqual(small, dict(full, copies=[]))
            photos = [r for r in full['copies'] if r['photoCount']]
            self.assertEqual(small['withPhotos'], len(photos))
            self.assertEqual(small['unlistedWithPhotos'], sum(not r['listed'] for r in photos))
            for args in ({'summaryOnly': 'true'}, {'summaryOnly': True, 'offset': 1}):
                self.assertTrue(self.call(token, NAME, args)[0]['isError'])
        with patch.object(store, 'require_module', side_effect=ModuleDisabledError('关闭')):
            data = self.call(token, NAME, {})[1]
            self.assertIsNone(data['xianyuSync'])
            self.assertEqual(data['copies'], full['copies'])

    def test_large_page(self):
        token = self.token('stock', 'inventory:read')
        store = self.server.RequestHandlerClass.services.store
        row = next(r for r in store.state()['records'] if r['status']=='domestic')
        for count in (66, 200, 201):
            records = [dict(row, id=f'{n:032x}') for n in range(count)]
            with patch.object(store, 'rows', return_value=records):
                result = self.call(token, NAME, {})[1]
                self.assertEqual(result['total'], count)
                self.assertEqual(len(result['copies']), min(200, count))
                self.assertEqual(bool(result['nextCursor']), count > 200)
                if count > 200:
                    last = self.call(token, NAME, {'cursor': result['nextCursor']})[1]
                    self.assertIsNone(last['nextCursor'])
                    self.assertEqual([r['id'] for r in last['copies']], [records[-1]['id']])


class TransportTests(TestCase):
    @patch('tools.obi_device.time.sleep')
    @patch('tools.obi_device.http.client.HTTPSConnection')
    def test_retry_read_only(self, connect, sleep):
        def run(name):
            payload = dict(method='tools/call', params=dict(name=name))
            return obi_device.post('https://example.test', '/mcp', payload, 'sample')
        broken, good = MagicMock(), MagicMock()
        broken.request.side_effect = TimeoutError()
        response = good.getresponse.return_value
        response.status = 200
        response.getheader.return_value = 'gzip'
        response.read.return_value = gzip.compress(json.dumps({'ok':True}).encode())
        connect.side_effect = [broken, good, broken, broken, broken]
        self.assertEqual(run(NAME), {'ok': True})
        broken.close.assert_called_once()
        self.assertEqual(connect.call_count, 2)
        with self.assertRaises(TimeoutError):
            run('save_listing_copy')
        self.assertEqual(connect.call_count, 3)
        with self.assertRaises(obi_device.Failure):
            run('get_xianyu_sync_status')
        self.assertEqual(connect.call_count, 5)
