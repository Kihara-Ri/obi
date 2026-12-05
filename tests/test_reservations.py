"""预定单：增删改、找到关联、不能上架、交付抵定金与撤销回退；只使用临时库。"""
import tempfile
import unittest
from pathlib import Path

from domain import ConflictError, ValidationError
from storage import Store


class ReservationTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.store = Store(Path(self.tmp.name) / 'db.sqlite3')
        self.a, self.b = self.store.save({'items': [
            {'title': 'Ys', 'artist': 'Joanna Newsom', 'price': '100', 'currency': 'CNY', 'date': '2026-09-07'},
            {'title': 'Pink', 'artist': 'Boris', 'price': '80', 'currency': 'CNY', 'date': '2026-09-07'},
        ]})['ids']

    def tearDown(self): self.tmp.cleanup()

    def doc(self): return self.store.state()['settings'].get('reservations-v1', {'revision': 0, 'people': []})

    def act(self, action, **kw):
        return self.store.change_reservations({'action': action, 'expectedRevision': self.doc()['revision'], **kw})

    def person(self):
        self.act('save_person', person={'name': '小林', 'due': '2026-12-20', 'deposit': '50'})
        pid = self.doc()['people'][0]['id']
        for title, artist in (('Ys', 'Joanna Newsom'), ('Pink', 'Boris'), ('Heaven', 'X')):
            self.act('save_item', personId=pid, item={'title': title, 'artist': artist, 'requirement': '初版'})
        return pid, [i['id'] for i in self.doc()['people'][0]['items']]

    def test_crud_and_revision(self):
        pid, items = self.person()
        p = self.doc()['people'][0]
        self.assertEqual((p['name'], p['deposit'], len(p['items']), p['items'][0]['status']), ('小林', '50.00', 3, 'wanted'))
        self.act('save_person', person={'id': pid, 'name': '小林同学', 'due': '', 'deposit': ''})
        self.assertEqual((self.doc()['people'][0]['name'], self.doc()['people'][0]['deposit']), ('小林同学', '0.00'))
        self.act('delete_item', personId=pid, itemId=items[2])
        self.assertEqual(len(self.doc()['people'][0]['items']), 2)
        with self.assertRaises(ConflictError):
            self.store.change_reservations({'action': 'delete_person', 'expectedRevision': 0, 'personId': pid})
        with self.assertRaises(ValidationError): self.act('save_person', person={'name': ' '})
        with self.assertRaises(ValidationError): self.act('save_item', personId=pid, item={'title': '', 'artist': ''})
        self.act('delete_person', personId=pid)
        self.assertEqual(self.doc()['people'], [])

    def test_found_blocks_listing_and_unlink(self):
        pid, items = self.person()
        self.act('found', personId=pid, itemId=items[0], recordId=self.a)
        self.assertEqual(self.doc()['people'][0]['items'][0]['status'], 'found')
        with self.assertRaises(ValidationError): self.act('found', personId=pid, itemId=items[1], recordId=self.a)
        with self.assertRaisesRegex(ValidationError, '小林'): self.store.bulk({'action': 'list', 'ids': [self.a]})
        self.act('unlink', personId=pid, itemId=items[0])
        self.store.bulk({'action': 'list', 'ids': [self.a]})
        with self.assertRaisesRegex(ValidationError, '已上架'):
            self.act('found', personId=pid, itemId=items[0], recordId=self.a)

    def test_deliver_partial_deposit_once_and_cancel(self):
        pid, items = self.person()
        self.act('found', personId=pid, itemId=items[0], recordId=self.a)
        self.act('found', personId=pid, itemId=items[1], recordId=self.b)
        sale = self.store.sell({'ids': [self.a], 'prices': {self.a: '150'}, 'fees': '0', 'date': '2026-09-08',
                                'channel': '私人', 'address': '小林', 'reservation': pid})['id']
        p = self.doc()['people'][0]
        self.assertEqual([i['status'] for i in p['items']], ['delivered', 'found', 'wanted'])
        self.assertEqual(p['depositSaleId'], sale)
        s = next(x for x in self.store.state()['sales'] if x['id'] == sale)
        self.assertEqual((s['gross'], s['reservation']['deposit']), ('150.00', '50.00'))
        sale2 = self.store.sell({'ids': [self.b], 'prices': {self.b: '90'}, 'fees': '0', 'date': '2026-09-09',
                                 'channel': '私人', 'reservation': pid})['id']
        s2 = next(x for x in self.store.state()['sales'] if x['id'] == sale2)
        self.assertEqual(s2['reservation']['deposit'], '0.00')  # 定金只抵一次
        with self.assertRaises(ValidationError): self.act('delete_person', personId=pid)
        self.store.sale_action({'id': sale, 'action': 'cancel'})
        p = self.doc()['people'][0]
        self.assertEqual([i['status'] for i in p['items']], ['found', 'delivered', 'wanted'])
        self.assertNotIn('depositSaleId', p)

    def test_deliver_requires_found_item_and_rolls_back(self):
        pid, _ = self.person()
        with self.assertRaises(ValidationError):
            self.store.sell({'ids': [self.a], 'gross': '150', 'fees': '0', 'date': '2026-09-08', 'reservation': pid})
        self.assertEqual(self.store.state()['sales'], [])
        self.assertEqual(next(r for r in self.store.state()['records'] if r['id'] == self.a)['status'], 'domestic')


if __name__ == '__main__':
    unittest.main()
