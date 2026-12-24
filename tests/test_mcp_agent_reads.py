"""MCP 第一档补缺：更正前能查副本版本、版本冲突附现状、交易能列未完成订单、写入记下调用方。"""
from contextlib import closing
import json
import unittest

from mcp_fixture import McpCase
from oauth_fixture import OAuthFixture
from tools.seed_samples import open_store


def last_audit(store, action):
    with closing(store.connect()) as db:
        row = db.execute('SELECT data FROM audit WHERE action=? ORDER BY id DESC LIMIT 1', (action,)).fetchone()
    return json.loads(row['data'])


class OpenOrdersTests(McpCase):
    def test_open_orders_track_missing_facts_and_writes_name_the_caller(self):
        token = self.token('上架Agent', 'listing:read', 'listing:sync', 'trading:write')
        rid = self.ids['lift-fists']
        self.assertEqual(self.call(token, 'list_open_orders', {})[1], {'orders': [], 'count': 0})
        result, text = self.call(token, 'list_open_orders', {'status': 'x'})
        self.assertTrue(result['isError'])
        _, package = self.call(token, 'get_listing_package', {'id': rid, 'photos': False})
        receipt = {'id': rid, 'revision': package['revision'], 'itemId': '100000000001', 'status': 'online',
                   'price': '95.00', 'shipping': {'mode': 'free'}, 'verifiedAt': '2026-10-08T05:30:00Z'}
        self.call(token, 'record_listing_receipt', receipt)
        self.call(token, 'record_paid_order', {'orderId': 'DEMO-1', 'itemId': '100000000001',
                                               'date': '2026-10-09', 'gross': '90.00'})
        _, listed = self.call(token, 'list_open_orders', {})
        order = listed['orders'][0]
        self.assertEqual((listed['count'], order['orderId'], order['paidDate'], order['missing']),
                         (1, 'DEMO-1', '2026-10-09', ['buyerReceived', 'settledDate']))
        self.assertEqual(len(order['items']), 1)
        self.call(token, 'record_settlement', {'orderId': 'DEMO-1', 'buyerReceived': True})
        self.assertEqual(self.call(token, 'list_open_orders', {})[1]['orders'][0]['missing'], ['settledDate'])
        self.call(token, 'record_settlement', {'orderId': 'DEMO-1', 'settledDate': '2026-10-14'})
        self.assertEqual(self.call(token, 'list_open_orders', {})[1]['count'], 0)

        from server.auth import client_api
        from server.mcp import mcp_activity
        self.assertIsNotNone(mcp_activity.last('client:上架Agent'))
        listed = client_api.manual_clients(self.root)
        self.assertIsNotNone(next(c for c in listed if c['name'] == '上架Agent')['lastUsed'])
        store = open_store(self.root)
        self.assertEqual(last_audit(store, '登记闲鱼上架回执')['via'], 'MCP · 上架Agent')
        self.assertEqual(last_audit(store, '销售 receive')['via'], 'MCP · 上架Agent')
        store.save({'id': rid, 'revision': store.get(store.connect(), 'records', rid)['revision'], 'title': '网页改名'})
        self.assertNotIn('via', last_audit(store, '修改专辑'))   # 网页端操作不带调用方


class CorrectionReadTests(OAuthFixture, unittest.TestCase):
    def test_find_copies_feeds_correction_and_conflict_returns_current_copy(self):
        access = self.exchange(self.approval('record:correct')['code'][0])[1]['access_token']

        def call(name, **arguments):
            return self.mcp(access, 'tools/call', name=name, arguments=arguments)[1]['result']

        rid = self.ids['wywh']
        with closing(self.svc.store.connect()) as db:
            record = self.svc.store.get(db, 'records', rid)
        found = call('find_copies', q=record['title'].split()[0])['structuredContent']['copies']
        copy = next(c for c in found if c['id'] == rid)
        self.assertEqual((copy['revision'], copy['title']), (record['revision'], record['title']))
        self.assertNotIn('cost', copy)
        self.assertEqual(call('find_copies', id=rid)['structuredContent']['copies'], [copy])
        self.assertEqual(call('find_copies', id='missing')['structuredContent']['code'], 'not_found')
        self.assertTrue(call('find_copies')['isError'])

        saved = call('correct_record_metadata', id=rid, revision=copy['revision'], title='更正一')['structuredContent']
        stale = call('correct_record_metadata', id=rid, revision=copy['revision'], title='更正二')
        self.assertTrue(stale['isError'])
        error = stale['structuredContent']
        self.assertEqual(error['code'], 'stale_revision')
        self.assertEqual((error['current']['revision'], error['current']['title']), (saved['revision'], '更正一'))
        self.assertEqual(json.loads(stale['content'][0]['text']), error)
        self.assertEqual(last_audit(self.svc.store, '更正副本资料')['via'], 'MCP · Sample MCP client')
        grant = self.http('/api/oauth/grants', owner=True)[1]['grants'][0]
        self.assertGreaterEqual(grant['lastUsed'], self.now - 5)   # 设置页「最近活动」


if __name__ == '__main__':
    unittest.main()
