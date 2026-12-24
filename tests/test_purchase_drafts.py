"""待确认买入：草稿校验、按链接去重、入账时同一事务取走草稿、丢弃，以及 MCP draft_purchase。"""
from contextlib import closing
from pathlib import Path
import tempfile
import unittest

from domain import ConflictError, ValidationError
from server.purchasing import purchase_drafts as drafts
from storage import Store
from mcp_fixture import McpCase

ITEM = {'artist': 'Pink Floyd', 'title': 'Wish You Were Here', 'price': '1800', 'currency': 'JPY',
        'url': 'https://shop.example/item/1', 'catalogNumber': 'SOPO-1', 'condition': 'B'}


class DraftStoreTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.store = Store(Path(tmp.name) / 'albums.sqlite3')

    def queue(self):
        with closing(self.store.connect()) as db:
            return drafts.pending(self.store, db)

    def test_clean_rejects_bad_input(self):
        for bad in ({**ITEM, 'owner': 'x'}, {**ITEM, 'title': ''}, {**ITEM, 'price': '0'},
                    {**ITEM, 'currency': 'USD'}, {**ITEM, 'url': 'javascript:alert(1)'}, {**ITEM, 'date': '2026-13-40'}):
            with self.assertRaises(ValidationError, msg=bad):
                drafts.add(self.store, [bad])
        with self.assertRaises(ValidationError):
            drafts.add(self.store, [])
        with self.assertRaises(ValidationError):
            drafts.add(self.store, [dict(ITEM, url=f'https://shop.example/{i}') for i in range(21)])
        self.assertEqual(self.queue(), [])

    def test_add_dedupes_by_url_and_save_takes_draft_once(self):
        first = drafts.add(self.store, [ITEM], via='采购Agent')
        again = drafts.add(self.store, [ITEM, {**ITEM, 'url': None, 'title': 'Animals'}])
        self.assertEqual(again['drafts'][0]['id'], first['drafts'][0]['id'])
        self.assertEqual(again['pending'], 2)
        draft = self.queue()[0]
        self.assertEqual((draft['price'], draft['via']), ('1800.00', '采购Agent'))
        record = {'title': draft['title'], 'artist': draft['artist'], 'date': '2026-12-10', 'currency': 'JPY',
                  'price': draft['price'], 'purchaseDraft': draft['id']}
        saved = self.store.save(dict(record))
        self.assertEqual(len(saved['ids']), 1)
        self.assertEqual([d['title'] for d in self.queue()], ['Animals'])
        with self.assertRaises(ConflictError):
            self.store.save(dict(record))                 # 第二次保存不会重复入账
        self.assertEqual(len([r for r in self.store.state()['records'] if r['title'] == 'Wish You Were Here']), 1)
        self.assertEqual(self.store.state()['settings'][drafts.KEY]['drafts'][0]['title'], 'Animals')

    def test_discard_and_module_off(self):
        added = drafts.add(self.store, [ITEM])['drafts'][0]
        self.assertEqual(drafts.discard(self.store, added['id'])['pending'], 0)
        self.assertEqual(drafts.discard(self.store, added['id'])['pending'], 0)   # 重复丢弃无害
        self.store.set_modules({'acquisition': False, 'trading': False, 'circulation': False, 'showcase': False})
        with self.assertRaises(ValidationError):
            drafts.add(self.store, [ITEM])


class DraftToolTests(McpCase):
    def test_tool_needs_scope_and_writes_only_drafts(self):
        buyer, drafter = self.token('只看', 'insight:read'), self.token('采购', 'insight:read', 'purchase:draft')
        names = lambda t: [x['name'] for x in self.rpc(t, 'tools/list')['result']['tools']]
        self.assertNotIn('draft_purchase', names(buyer))
        self.assertIn('draft_purchase', names(drafter))
        before = len(Store(self.root / 'albums.sqlite3').state()['records'])
        result, data = self.call(drafter, 'draft_purchase', {'items': [ITEM]})
        self.assertFalse(result['isError'], data)
        self.assertEqual((data['pending'], data['drafts'][0]['via']), (1, 'MCP · 采购'))
        result, data = self.call(drafter, 'draft_purchase', {'items': [{**ITEM, 'price': '-1'}]})
        self.assertEqual((result['isError'], data['code']), (True, 'invalid_argument'))
        self.assertEqual(len(Store(self.root / 'albums.sqlite3').state()['records']), before)


if __name__ == '__main__':
    unittest.main()
