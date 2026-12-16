"""MCP 接口约定（第二档）：返回符合 outputSchema、错误带 code、列表统一 cursor 翻页、商品状态同步、权限打包。"""
from contextlib import closing
import json
import unittest

from server import client_scope_storage as storage, mcp_tools
from server.oauth_protocol import bundles_of
from tools.seed_samples import open_store
from mcp_fixture import McpCase

EVERY = ['listing:read', 'trading:write', 'collection:read', 'insight:read', 'collection:list', 'inventory:read',
         'record:correct', 'purchase:draft', 'reserve:read', 'reserve:write', 'catalog:read', 'reserve:add', 'reserve:edit', 'reserve:repair',
         'edition:write', 'copy:write', 'ledger:read', 'purchase:write', 'shipment:write', 'sale:write', 'customer:write']
TYPES = {'string': str, 'integer': int, 'boolean': bool, 'object': dict, 'array': list, 'null': type(None)}


def conforms(value, schema, path='$'):
    """够用的 JSON Schema 子集：type（含联合）、enum、required、properties、items。"""
    kinds = schema.get('type')
    if kinds is not None:
        kinds = [kinds] if isinstance(kinds, str) else kinds
        ok = any(isinstance(value, TYPES[k]) and not (k == 'integer' and isinstance(value, bool)) for k in kinds)
        assert ok, f'{path}: {value!r} 不是 {kinds}'
    if 'enum' in schema:
        assert value in schema['enum'], f'{path}: {value!r} 不在 {schema["enum"]}'
    if isinstance(value, dict):
        for key in schema.get('required', []):
            assert key in value, f'{path}: 缺 {key}'
        for key, sub in schema.get('properties', {}).items():
            if key in value:
                conforms(value[key], sub, f'{path}.{key}')
    if isinstance(value, list) and 'items' in schema:
        for i, item in enumerate(value):
            conforms(item, schema['items'], f'{path}[{i}]')


class ContractTests(McpCase):
    def setUp(self):
        super().setUp()
        self.t = self.token('全部', *EVERY)
        self.rid = self.ids['lift-fists']

    def ok(self, name, **args):
        result, data = self.call(self.t, name, args)
        self.assertFalse(result['isError'], (name, data))
        conforms(data, mcp_tools.BY_NAME[name]['outputSchema'], name)
        return data

    def error(self, name, **args):
        result, data = self.call(self.t, name, args)
        self.assertTrue(result['isError'], name)
        self.assertEqual(result['structuredContent'], data)
        self.assertLessEqual({'code', 'message', 'retryable', 'hint'}, data.keys())
        return data

    def test_every_tool_declares_and_meets_output_schema(self):
        listed = self.rpc(self.t, 'tools/list')['result']['tools']
        self.assertEqual(len(listed), len(mcp_tools.TOOLS))
        self.assertTrue(all(t['outputSchema']['type'] == 'object' for t in listed))
        self.ok('get_purchase_profile')
        self.ok('evaluate_candidates', candidates=[{'ref': 'a', 'artist': 'Pink Floyd', 'title': 'Wish You Were Here'}])
        self.ok('list_cd_albums')
        self.ok('list_domestic_inventory')
        self.ok('find_purchases', q='Pink')
        self.ok('find_listing_copies', q='Lift')
        self.ok('list_open_orders')
        self.ok('draft_purchase', items=[{'artist': 'Pink Floyd', 'title': 'Animals', 'price': '2400'}])
        copy = self.ok('find_copies', id=self.rid)['copies'][0]
        saved = self.ok('correct_record_metadata', id=self.rid, revision=copy['revision'], title='示例更正')
        package = self.ok('get_listing_package', id=self.rid, photos=False)
        self.assertGreater(package['revision'], copy['revision'])
        self.assertEqual(saved['revision'], package['revision'])
        receipt = self.ok('record_listing_receipt', id=self.rid, revision=package['revision'], itemId='100000000009',
                          status='online', price='95.00', shipping={'mode': 'free'}, verifiedAt='2026-12-01T10:00:00Z')
        self.ok('record_paid_order', orderId='DEMO-CONTRACT-1', itemId='100000000009', date='2026-12-02', gross='90.00')
        self.ok('record_settlement', orderId='DEMO-CONTRACT-1', buyerReceived=True)
        self.assertTrue(receipt['listed'])

    def test_errors_carry_codes(self):
        self.assertEqual(self.error('find_copies', id='0' * 32)['code'], 'not_found')
        self.assertEqual(self.error('find_purchases', q='')['code'], 'invalid_argument')
        self.assertEqual(self.error('find_purchases', q='a', cursor='bm9wZTox')['code'], 'invalid_cursor')
        other = self.ok('find_copies', q='Pink')
        if other['nextCursor']:                       # 游标只在发出它的工具里有效
            self.assertEqual(self.error('find_purchases', q='a', cursor=other['nextCursor'])['code'], 'invalid_cursor')
        open_store(self.root).set_modules({'acquisition': True, 'trading': False, 'circulation': True, 'showcase': False})
        off = self.error('list_open_orders')
        self.assertEqual((off['code'], off['retryable']), ('module_off', False))

    def test_cursor_walks_every_copy_once(self):
        first = self.ok('find_copies', q='a')
        seen, cursor = [c['id'] for c in first['copies']], first['nextCursor']
        while cursor:
            page = self.ok('find_copies', q='a', cursor=cursor)
            seen += [c['id'] for c in page['copies']]
            cursor = page['nextCursor']
        self.assertEqual(len(seen), first['total'])
        self.assertEqual(len(set(seen)), len(seen))

    def test_listing_status_sync(self):
        package = self.ok('get_listing_package', id=self.rid, photos=False)
        base = {'id': self.rid, 'itemId': '100000000010', 'verifiedAt': '2026-12-03T08:00:00Z'}
        self.assertIsNone(package['xianyuItemId'])
        early = self.error('update_listing_status', **base, revision=package['revision'], status='offline')
        self.assertEqual(early['code'], 'conflict')     # 还没有上架回执
        receipt = self.ok('record_listing_receipt', **base, revision=package['revision'], status='online',
                          price='95.00', shipping={'mode': 'free'})
        self.assertEqual(self.ok('get_listing_package', id=self.rid, photos=False)['xianyuItemId'], base['itemId'])
        cheaper = self.ok('update_listing_status', **base, revision=receipt['revision'], status='online', price='88.00')
        self.assertEqual((cheaper['price'], cheaper['listed'], cheaper['revision']), ('88.00', True, receipt['revision']))
        down = {**base, 'revision': receipt['revision'], 'status': 'offline', 'verifiedAt': '2026-12-04T08:00:00Z'}
        off = self.ok('update_listing_status', **down)
        self.assertEqual((off['listed'], off['price'], off['revision']), (False, '88.00', receipt['revision'] + 1))
        snapshot = self.ok('get_listing_package', id=self.rid, photos=False)
        self.assertEqual((snapshot['listed'], snapshot['xianyuItemId']), (False, base['itemId']))
        self.assertEqual(self.ok('update_listing_status', **down), off)      # 原样重试
        stale = self.error('update_listing_status', **{**down, 'verifiedAt': '2026-12-05T08:00:00Z'})
        self.assertEqual(stale['code'], 'conflict')
        back = self.ok('update_listing_status', **base, revision=off['revision'], status='online')
        self.assertEqual((back['listed'], back['price']), (True, '88.00'))
        with closing(open_store(self.root).connect()) as db:
            record = open_store(self.root).get(db, 'records', self.rid)
        self.assertTrue(record['listed'])
        self.assertIn('100000000010', record['listingUrl'])


class ScopeStorageTests(unittest.TestCase):
    def test_correction_scope_round_trips_and_older_releases_skip_it(self):
        clients = [{'name': 'a', 'scopes': ['listing:read', 'inventory:read', 'record:correct'], 'sha256': '0' * 64},
                   {'name': 'b', 'scopes': ['record:correct'], 'sha256': '1' * 64},
                   {'name': 'c', 'scopes': ['inventory:read'], 'sha256': '2' * 64}]
        stored = storage.encode_clients({'version': 1, 'clients': [dict(c) for c in clients]})
        visible = json.dumps([stored['clients'], stored.get('extendedClients', [])])
        self.assertNotIn('record:correct', visible)            # 旧版本只读这两处
        self.assertEqual([c['name'] for c in stored['futureClients']], ['b'])
        self.assertEqual(storage.decode_clients(json.loads(json.dumps(stored))),
                         [clients[0], clients[2], clients[1]])

    def test_draft_scope_is_kept_apart_so_rollback_drops_only_it(self):
        clients = [{'name': 'a', 'scopes': ['collection:read', 'insight:read', 'purchase:draft'], 'sha256': '0' * 64},
                   {'name': 'b', 'scopes': ['purchase:draft'], 'sha256': '1' * 64}]
        stored = storage.encode_clients({'version': 1, 'clients': [dict(c) for c in clients]})
        older = json.dumps({k: v for k, v in stored.items() if k not in ('laterScopes', 'laterClients')})
        self.assertNotIn('purchase:draft', older)
        self.assertEqual(stored['laterScopes'], {'a': ['purchase:draft']})
        self.assertEqual([c['name'] for c in stored['laterClients']], ['b'])
        self.assertEqual(storage.decode_clients(json.loads(json.dumps(stored))), clients)
        self.assertEqual([b['label'] for b in bundles_of(['insight:read', 'collection:read'])], [])
        self.assertEqual([b['label'] for b in bundles_of(['insight:read', 'collection:read', 'purchase:draft'])], ['采购'])
        self.assertEqual([b['label'] for b in bundles_of(['insight:read', 'purchase:draft', 'reserve:read', 'reserve:write', 'catalog:read', 'reserve:add', 'reserve:edit', 'reserve:repair'])],
                         ['找唱片'])

    def test_bundles_cover_requested_scopes(self):
        self.assertEqual([b['label'] for b in bundles_of(['mcp:connect', 'listing:read', 'trading:write', 'record:correct'])],
                         ['上架卖货', '校对资料'])
        self.assertEqual(bundles_of(['listing:read']), [])


if __name__ == '__main__':
    unittest.main()
