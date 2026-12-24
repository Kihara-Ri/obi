"""对话回执沿真实 MCP HTTP 链路关联活动记录，仅使用临时实例。"""
import json
from unittest.mock import patch
from mcp_fixture import McpCase
from server.activity import Journal
from server.mcp.mcp_receipts import ICONS, STATES, public


class ReceiptTests(McpCase):
    def setUp(self):
        super().setUp()
        self.enable_reviews()
        self.a = self.token('A', 'listing:read', 'copy:write')
        self.args = dict(id=self.ids['lift-fists'], photos=False)

    def invoke(self, name, **args):
        reply, body = self.call(self.a, name, args)
        receipt = reply['_meta']['obi/receipt']
        self.assertEqual(receipt, json.loads(reply['content'][1]['text'])['receipt'])
        self.assertEqual(body, reply['structuredContent'])
        self.assertEqual(receipt['tool'], name)
        return receipt, body

    def test_icons_include_historical_rows(self):
        self.assertEqual(set(ICONS), set(STATES.values()))
        for outcome, status in STATES.items():
            receipt = dict(status=status, outcome=outcome, action='测试', durationMs=1)
            r = public(dict(receipt=receipt, id='a'*24, at=1))
            self.assertTrue(r['line'].startswith(r['icon'] + ' Obi MCP'))
            self.assertEqual(r['icon'] == '✓', status in ('success','committed'))
            self.assertIn(outcome, r['line'])
            self.assertEqual(r['id'], 'a'*24)
            self.assertNotIn(r['id'], r['line'])
            self.assertTrue(r['line'].endswith('1 ms'))

    def test_private_lookup(self):
        first, _ = self.invoke('get_listing_package', **self.args)
        bad, _ = self.invoke('get_listing_package')
        self.assertEqual(bad['status'], 'failed')
        ids = [bad['id'], first['id']]
        lookup = 'get_operation_receipts'
        query, result = self.invoke(lookup, ids=ids)
        self.assertNotIn(query['id'], ids)
        self.assertEqual(result['receipts'], [bad, first])
        self.assertEqual(result['counts'], dict(success=1, failed=1))
        other = self.token('B', 'listing:read', 'copy:write')
        self.assertEqual(self.call(other, lookup, dict(ids=ids))[1]['unavailable'], ids)
        page = json.loads(self.http('GET', '/api/clients/activity', headers=self.owner)[1])
        row = next(r for r in page['items'] if r['id'] == first['id'])
        self.assertIn('#' + row['id'], row['detail'])
        self.assertNotIn('receiptOwner', row)
        for values in ([], ids*2, ['x'], [f'{i:024x}' for i in range(51)]):
            self.assertTrue(self.call(self.a, lookup, dict(ids=values))[0]['isError'])

    def test_approval_and_replay(self):
        _, before = self.invoke('get_listing_package', **self.args)
        name = 'save_listing_copy'
        preview, result = self.invoke(name, input=dict(id=self.args['id'], revision=before['revision'],
                                                      title='测试内容', body='保密正文'))
        self.assertEqual(preview['status'], 'preview')
        self.assertNotIn('保密正文', str(preview))
        plan = result['plan']
        blocked, _ = self.invoke(name, plan=plan)
        self.assertEqual((blocked['status'], blocked['reason']), ('blocked', '尚未批准'))
        self.approve(plan)
        saved, data = self.invoke(name, plan=plan)
        self.assertEqual(saved['status'], 'committed')
        self.assertIn('已回读核验', saved['line'])
        self.assertEqual(saved['previousRevision']+1, saved['revision'])
        replay, same = self.invoke(name, plan=plan)
        self.assertEqual(same, data)
        self.assertEqual(replay['status'], 'replayed')
        self.assertNotEqual(saved['id'], replay['id'])

    def test_no_invented_id(self):
        with patch.object(Journal, 'append', return_value=None):
            result, _ = self.invoke('get_listing_package', **self.args)
        self.assertFalse(result['persisted'])
        self.assertTrue(result['line'].startswith('⚠︎ '))
        self.assertNotIn('id', result)
        self.assertIn('未保存', result['line'])
