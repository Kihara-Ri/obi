"""委托的 Agent 入口：查在找的、给出目标、加专辑（去重 / needs_choice）、改状态、撤销，草稿入账自动标记找到，
以及 MCP 工具、卡片资源（MCP Apps）。"""
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from domain import ConflictError, ValidationError
from server.purchasing import purchase_drafts as drafts
from server.reservations import wanted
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

    def test_withdraw_only_agent_items_and_status_round_trip(self):
        doc = self.store.change_reservations({'action': 'add_items', 'personId': 'me', 'orderId': 'me',
                                              'items': [ALBUM], 'expectedRevision': 0})
        mine = doc['mine'][0]['id']
        found = wanted.set_status(self.store, mine, 'found', doc['revision'])
        self.assertEqual(found['item']['status'], 'found')
        same = wanted.set_status(self.store, mine, 'found', found['revision'])
        self.assertEqual(same['revision'], found['revision'])           # 已是目标状态：原样返回
        back = wanted.set_status(self.store, mine, 'wanted', found['revision'])
        self.assertEqual(back['item']['status'], 'wanted')
        with self.assertRaises(ValidationError):
            wanted.set_status(self.store, mine, 'delivered', back['revision'])

    def test_draft_for_wanted_item_marks_found_when_booked(self):
        made = self.store.change_reservations(dict(action='new_order', customer={'name': '小林'}, order={},
                                                   items=[ALBUM], expectedRevision=self.rev()))
        item_id = made['people'][0]['orders'][0]['items'][0]['id']
        draft = drafts.add(self.store, [{'artist': ALBUM['artist'], 'title': ALBUM['title'], 'price': '3000',
                                         'wantedItemId': item_id}])['drafts'][0]
        self.assertEqual(draft['wantedFor'], '小林')
        with self.assertRaises(ValidationError):
            drafts.add(self.store, [{'artist': 'a', 'title': 'b', 'price': '1', 'wantedItemId': 'nope'}])
        record = {'title': ALBUM['title'], 'artist': ALBUM['artist'], 'date': '2026-12-10',
                  'currency': 'JPY', 'price': '3000', 'purchaseDraft': draft['id']}
        # 消费草稿并关联委托后，审计异常必须令所有步骤一起回滚。
        before = self.store.state()
        with patch.object(self.store, 'audit', side_effect=RuntimeError('audit failed')):
            with self.assertRaisesRegex(RuntimeError, 'audit failed'):
                self.store.save(dict(record))
        self.assertEqual(self.store.state()['records'], before['records'])
        self.assertEqual(self.store.state()['settings'], before['settings'])
        saved = self.store.save(dict(record))
        item = wanted.view(*wanted.find(wanted.load(self.store), item_id))
        self.assertEqual((item['status'], item['recordId']), ('found', saved['ids'][0]))
        self.assertEqual(wanted.load(self.store)['revision'], made['revision'] + 1)


class WantedToolTests(McpCase):
    def test_tools_scopes_card_and_flow(self):
        reader, finder = self.token('只看', 'reserve:read'), self.token('找唱片', 'reserve:read', 'reserve:write', 'catalog:read', 'reserve:add')
        names = lambda t: [x['name'] for x in self.rpc(t, 'tools/list')['result']['tools']]
        self.assertEqual([n for n in names(reader) if 'wanted' in n], ['list_wanted'])
        tools = {x['name']: x for x in self.rpc(finder, 'tools/list')['result']['tools']}
        self.assertEqual(tools['choose_wanted_target']['_meta']['ui']['resourceUri'], CARD)
        self.assertEqual(tools['withdraw_wanted']['_meta']['ui']['visibility'], ['app'])
        self.assertNotIn('_meta', tools['add_wanted'])
        self.assertNotIn('_meta', tools['list_wanted'])
        self.assertEqual(self.rpc(reader, 'resources/list')['result']['resources'][0]['uri'], CARD)
        listed = self.rpc(finder, 'resources/list')['result']['resources']
        self.assertEqual([(r['uri'], r['mimeType']) for r in listed], [(CARD, MIME)])
        page = self.rpc(finder, 'resources/read', {'uri': CARD})['result']['contents'][0]
        self.assertIn('ui/initialize', page['text'])
        self.assertNotIn('/*CARD_JS*/', page['text'])
        self.assertIn('error', self.rpc(finder, 'resources/read', {'uri': 'ui://obi/nope'}))

        from unittest.mock import patch
        from tools.seed_samples import wanted_group
        with patch('server.catalog.release_catalog.ReleaseCatalog._mb_json', return_value={'release-groups': [wanted_group()]}), \
                patch('server.catalog.group_covers.attach_covers'):
            _, data = self.call(finder, 'search_albums', {'text': wanted_group()['title']})
        ref = data['candidates'][0]['candidate']
        result, data = self.call(finder, 'choose_wanted_target', {'candidate': ref})
        self.assertEqual((data['view'], data['matches']), ('target', []))
        _, plan = self.call(finder, 'prepare_wanted', dict(target={'kind': 'mine'}, candidates=[ref], revision=0))
        result, data = self.call(finder, 'add_wanted', {'plan': plan['plan']})
        self.assertFalse(result['isError'], data)
        item = data['added'][0]
        self.assertEqual(item['via'], 'MCP · 找唱片')
        result, data = self.call(finder, 'show_find', {'itemId': item['id'], 'find': {'price': '2800'}})
        self.assertEqual((data['view'], data['canDraft']), ('find', False))
        result, data = self.call(finder, 'update_wanted_status', {'itemId': item['id'], 'status': 'found',
                                                                 'revision': data['revision']})
        self.assertEqual(data['item']['status'], 'found')
        result, data = self.call(reader, 'list_wanted', {'status': 'found'})
        self.assertEqual([i['title'] for i in data['items']], [wanted_group()['title']])
        self.assertIn('find_album', [p['name'] for p in self.rpc(finder, 'prompts/list')['result']['prompts']])


if __name__ == '__main__':
    unittest.main()
