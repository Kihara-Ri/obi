"""The old JSON and receipt remain intact; the fixed display is deterministic."""
import json
from mcp_fixture import McpCase
from server.mcp import mcp_presentation
from server.reservations import wanted


class PresentationTests(McpCase):
    def setUp(self):
        super().setUp()
        self.t = self.token('sample', 'reserve:read', 'collection:read', 'inventory:read',
                            'listing:read', 'copy:write')

    def ask(self, tool, **args):
        reply, payload = self.call(self.t, tool, args)
        self.assertEqual(reply['structuredContent'], payload)
        extra = json.loads(reply['content'][1]['text'])
        self.assertEqual(extra['receipt'], reply['_meta']['obi/receipt'])
        self.assertEqual(extra.get('summary'), reply['_meta'].get('obi/summary'))
        presentation = extra['presentation']
        self.assertEqual(presentation, reply['_meta'][mcp_presentation.KEY])
        self.assertEqual(presentation['version'], 1)
        self.assertIn('状态：', presentation['text'])
        self.assertNotIn(extra['receipt']['id'], presentation['text'])
        return presentation['text'], payload, extra['receipt']

    def test_fixed_list_query_and_no_mutation(self):
        store = self.server.RequestHandlerClass.services.store
        doc = store.change_reservations({'action': 'add_items', 'personId': 'me', 'orderId': 'me',
                                        'items': [{'title': '测试专辑', 'artist': '测试艺人'}], 'expectedRevision': 0})
        first, payload, receipt = self.ask('list_wanted')
        second, same, another = self.ask('list_wanted')
        self.assertEqual(first, second)
        self.assertEqual(payload, same)
        self.assertNotEqual(receipt['id'], another['id'])
        self.assertIn('《测试专辑》 测试艺人｜归属：自己｜状态：待找｜版本要求：不限版本', first)
        self.assertEqual(wanted.load(store)['revision'], doc['revision'])
        self.assertIn('总数：0', self.ask('list_wanted', q='绝不存在的测试专辑')[0])

    def test_fixed_inventory_and_error(self):
        a, payload, _ = self.ask('list_domestic_inventory', summaryOnly=True)
        b, _, _ = self.ask('list_domestic_inventory', summaryOnly=True)
        self.assertEqual(a, b)
        self.assertIn(f"国内库存：{payload['total']}", a)
        self.assertIn('最近完整同步：', a)
        error, data, _ = self.ask('get_listing_package', id='0'*32)
        self.assertIn('原因：' + data['message'], error)
        self.assertIn('后续：' + data['hint'], error)

    def test_preview_commit_and_replay_stay_distinct(self):
        rid = self.ids['lift-fists']
        self.complete(rid)
        self.enable_reviews()
        _, package, _ = self.ask('get_listing_package', id=rid, photos=False)
        preview, plan, _ = self.ask('save_listing_copy', input=dict(id=rid, revision=package['revision'],
                                                                   title='样本', body='不要展示的正文'))
        self.assertIn('状态：已预览', preview)
        self.approve(plan['plan'])
        commit, _, _ = self.ask('save_listing_copy', plan=plan['plan'])
        self.assertIn('状态：已提交', commit)
        self.assertNotIn('不要展示的正文', commit)
        replay, _, _ = self.ask('save_listing_copy', plan=plan['plan'])
        self.assertIn('状态：回放', replay)

    def test_lists_paginate_previews_and_preserve_labels(self):
        result = {'total': 13, 'items': [
            {'title': f'Album {i}', 'artist': 'Artist', 'owner': {'kind': 'customer', 'name': 'Sample'},
             'status': 'wanted', 'requirement': ''} for i in range(13)]}
        receipt = {'tool': 'list_wanted', 'action': '查委托', 'outcome': '成功'}
        text = mcp_presentation.build(receipt, result, None)['text']
        self.assertEqual(text.count('｜归属：Sample｜状态：待找｜版本要求：不限版本'), 10)
        self.assertIn('本摘要仅展示前 10 项', text)
        self.assertIn('总数：13', text)
