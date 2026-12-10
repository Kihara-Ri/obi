"""委托的 Agent 入口：查在找的、给出目标、加专辑（去重 / needs_choice）、改状态、撤销，草稿入账自动标记找到，
以及 MCP 工具、卡片资源（MCP Apps）。"""
from pathlib import Path
import tempfile
import unittest

from domain import ConflictError, ValidationError
from server import purchase_drafts as drafts, wanted
from server.mcp_apps import CARD, MIME
from storage import Store
from mcp_fixture import McpCase

ALBUM = {'artist': 'Fishmans', 'title': '空中キャンプ', 'requirement': '初版带侧标'}


class WantedStoreTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.store = Store(Path(tmp.name) / 'albums.sqlite3')

    def rev(self):
        return wanted.load(self.store)['revision']

    def test_needs_choice_lists_targets_and_mine_add_dedupes(self):
        with self.assertRaises(wanted.NeedsChoice) as caught:
            wanted.add(self.store, None, [ALBUM], self.rev(), 'MCP · ChatGPT')
        self.assertEqual(caught.exception.data['code'], 'needs_choice')
        self.assertEqual(caught.exception.data['people'], [])
        first = wanted.add(self.store, {'kind': 'mine'}, [ALBUM], self.rev(), 'MCP · ChatGPT')
        self.assertEqual(len(first['added']), 1)
        self.assertEqual((first['target']['kind'], first['added'][0]['via']), ('mine', 'MCP · ChatGPT'))
        again = wanted.add(self.store, {'kind': 'mine'}, [{**ALBUM, 'title': '空中キャンプ '}], self.rev(), None)
        self.assertEqual((again['added'], [i['id'] for i in again['existing']]), ([], [first['added'][0]['id']]))
        self.assertEqual(again['revision'], first['revision'])          # 没写入
        self.assertEqual(wanted.listing(self.store, 'キャンプ')['total'], 1)

    def test_new_customer_order_and_withdraw_cleans_up(self):
        made = wanted.add(self.store, {'kind': 'new_customer', 'name': '小林'}, [ALBUM], self.rev(), 'MCP · ChatGPT')
        self.assertEqual(made['created'], {'person': True, 'order': True})
        pid, oid = made['target']['personId'], made['target']['orderId']
        more = wanted.add(self.store, {'kind': 'order', 'personId': pid, 'orderId': oid},
                          [{'artist': 'Cornelius', 'title': 'Fantasma'}], made['revision'], 'MCP · ChatGPT')
        self.assertEqual((more['created'], more['target']['name']), ({'person': False, 'order': False}, '小林'))
        picks = wanted.targets(self.store, ALBUM)
        self.assertEqual([m['owner']['name'] for m in picks['matches']], ['小林'])
        self.assertEqual(picks['people'][0]['orders'][0]['wanted'], 2)
        with self.assertRaises(ConflictError):
            wanted.add(self.store, {'kind': 'mine'}, [ALBUM], made['revision'], None)   # 旧版本号
        rev = wanted.withdraw(self.store, [more['added'][0]['id']], more['revision'])['revision']
        out = wanted.withdraw(self.store, [made['added'][0]['id']], rev, made['created'])
        self.assertEqual(wanted.load(self.store)['people'], [])          # 空出来的新委托、新客户一起删
        self.assertGreater(out['revision'], rev)

    def test_withdraw_only_agent_items_and_status_round_trip(self):
        doc = self.store.change_reservations({'action': 'add_items', 'personId': 'me', 'orderId': 'me',
                                              'items': [ALBUM], 'expectedRevision': 0})
        mine = doc['mine'][0]['id']
        with self.assertRaises(ValidationError):
            wanted.withdraw(self.store, [mine], doc['revision'])        # 用户自己加的不能撤销
        found = wanted.set_status(self.store, mine, 'found', doc['revision'])
        self.assertEqual(found['item']['status'], 'found')
        same = wanted.set_status(self.store, mine, 'found', found['revision'])
        self.assertEqual(same['revision'], found['revision'])           # 已是目标状态：原样返回
        back = wanted.set_status(self.store, mine, 'wanted', found['revision'])
        self.assertEqual(back['item']['status'], 'wanted')
        with self.assertRaises(ValidationError):
            wanted.set_status(self.store, mine, 'delivered', back['revision'])

    def test_draft_for_wanted_item_marks_found_when_booked(self):
        made = wanted.add(self.store, {'kind': 'new_customer', 'name': '小林'}, [ALBUM], self.rev(), None)
        item_id = made['added'][0]['id']
        draft = drafts.add(self.store, [{'artist': ALBUM['artist'], 'title': ALBUM['title'], 'price': '3000',
                                         'wantedItemId': item_id}])['drafts'][0]
        self.assertEqual(draft['wantedFor'], '小林')
        with self.assertRaises(ValidationError):
            drafts.add(self.store, [{'artist': 'a', 'title': 'b', 'price': '1', 'wantedItemId': 'nope'}])
        saved = self.store.save({'title': ALBUM['title'], 'artist': ALBUM['artist'], 'date': '2026-12-10',
                                 'currency': 'JPY', 'price': '3000', 'purchaseDraft': draft['id']})
        item = wanted.view(*wanted.find(wanted.load(self.store), item_id))
        self.assertEqual((item['status'], item['recordId']), ('found', saved['ids'][0]))
        self.assertEqual(wanted.load(self.store)['revision'], made['revision'] + 1)


class WantedToolTests(McpCase):
    def test_tools_scopes_card_and_flow(self):
        reader, finder = self.token('只看', 'reserve:read'), self.token('找唱片', 'reserve:read', 'reserve:write')
        names = lambda t: [x['name'] for x in self.rpc(t, 'tools/list')['result']['tools']]
        self.assertEqual([n for n in names(reader) if 'wanted' in n], ['list_wanted'])
        tools = {x['name']: x for x in self.rpc(finder, 'tools/list')['result']['tools']}
        self.assertEqual(tools['choose_wanted_target']['_meta']['ui']['resourceUri'], CARD)
        self.assertEqual(tools['withdraw_wanted']['_meta']['ui']['visibility'], ['app'])
        self.assertNotIn('_meta', tools['add_wanted'])
        self.assertEqual(self.rpc(reader, 'resources/list')['result']['resources'], [])
        listed = self.rpc(finder, 'resources/list')['result']['resources']
        self.assertEqual([(r['uri'], r['mimeType']) for r in listed], [(CARD, MIME)])
        page = self.rpc(finder, 'resources/read', {'uri': CARD})['result']['contents'][0]
        self.assertIn('ui/initialize', page['text'])
        self.assertNotIn('/*CARD_JS*/', page['text'])
        self.assertIn('error', self.rpc(finder, 'resources/read', {'uri': 'ui://obi/nope'}))

        result, data = self.call(finder, 'choose_wanted_target', ALBUM)
        self.assertFalse(result['isError'], data)
        self.assertEqual((data['view'], data['matches']), ('target', []))
        result, data = self.call(finder, 'add_wanted', {'items': [ALBUM], 'revision': data['revision']})
        self.assertEqual((result['isError'], data['code']), (True, 'needs_choice'))
        result, data = self.call(finder, 'add_wanted', {'target': {'kind': 'mine'}, 'items': [ALBUM], 'revision': 99})
        self.assertEqual(data['code'], 'stale_revision')
        result, data = self.call(finder, 'add_wanted', {'target': {'kind': 'mine'}, 'items': [ALBUM],
                                                       'revision': data['current']['revision']})
        self.assertFalse(result['isError'], data)
        item = data['added'][0]
        self.assertEqual(item['via'], 'MCP · 找唱片')
        result, data = self.call(finder, 'show_find', {'itemId': item['id'], 'find': {'price': '2800'}})
        self.assertEqual((data['view'], data['canDraft']), ('find', False))
        result, data = self.call(finder, 'update_wanted_status', {'itemId': item['id'], 'status': 'found',
                                                                 'revision': data['revision']})
        self.assertEqual(data['item']['status'], 'found')
        result, data = self.call(reader, 'list_wanted', {'status': 'found'})
        self.assertEqual([i['title'] for i in data['items']], [ALBUM['title']])
        self.assertIn('find_album', [p['name'] for p in self.rpc(finder, 'prompts/list')['result']['prompts']])


if __name__ == '__main__':
    unittest.main()
