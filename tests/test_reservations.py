"""预定（客户 › 委托 › 专辑）：增删改、找到关联、不能上架、交付按委托抵定金与撤销回退、旧版数据迁移；只使用临时库。"""
import json
import tempfile
import unittest
from contextlib import closing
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

    def order(self, customer, deposit='50', titles=(('Ys', 'Joanna Newsom'), ('Pink', 'Boris'), ('Heaven', 'X'))):
        self.act('new_order', customer=customer, order={'due': '2026-12-20', 'deposit': deposit},
                 items=[{'title': t, 'artist': a, 'requirement': '初版'} for t, a in titles])
        person = next(p for p in self.doc()['people'] if p['name'] == (customer.get('name') or p['name']))
        return person['id'], person['orders'][-1]

    def test_customer_orders_and_revision(self):
        pid, first = self.order({'name': '小林'})
        self.assertEqual((first['deposit'], len(first['items']), first['items'][0]['status']), ('50.00', 3, 'wanted'))
        # 同名客户沿用；按 id 也能加
        self.order({'name': '小林'}, deposit='', titles=(('Loveless', ''),))
        self.order({'id': pid}, deposit='', titles=(('Pink', ''),))
        self.assertEqual((len(self.doc()['people']), len(self.doc()['people'][0]['orders'])), (1, 3))
        self.act('save_person', person={'id': pid, 'name': '小林同学', 'note': '常客'})
        self.act('save_order', personId=pid, order={'id': first['id'], 'due': '', 'deposit': '30', 'note': '急'})
        o = self.doc()['people'][0]['orders'][0]
        self.assertEqual((self.doc()['people'][0]['name'], o['deposit'], o['due'], o['note']), ('小林同学', '30.00', '', '急'))
        self.act('save_item', personId=pid, orderId=first['id'], item={'title': 'Moon', 'artist': ''})
        self.act('delete_item', personId=pid, itemId=first['items'][2]['id'])
        self.assertEqual([i['title'] for i in self.doc()['people'][0]['orders'][0]['items']], ['Ys', 'Pink', 'Moon'])
        self.act('delete_order', personId=pid, orderId=self.doc()['people'][0]['orders'][2]['id'])
        self.assertEqual(len(self.doc()['people'][0]['orders']), 2)
        with self.assertRaises(ConflictError):
            self.store.change_reservations({'action': 'delete_person', 'expectedRevision': 0, 'personId': pid})
        with self.assertRaises(ValidationError): self.act('new_order', customer={'name': ' '}, order={}, items=[{'title': 'A'}])
        with self.assertRaises(ValidationError): self.act('new_order', customer={'id': pid}, order={}, items=[])
        with self.assertRaises(ValidationError):
            self.act('save_item', personId=pid, orderId=first['id'], item={'title': '', 'artist': ''})
        self.act('delete_person', personId=pid)
        self.assertEqual(self.doc()['people'], [])

    def test_found_first_then_link_record(self):
        """点圆圈只记找到（不关联副本），之后再扫码入库 / 从库里选一张关联；取消找到回到待找。"""
        pid, o = self.order({'name': '小林'})
        ys, pink = o['items'][0]['id'], o['items'][1]['id']
        self.act('found', personId=pid, itemId=ys, recordId=None)
        item = self.doc()['people'][0]['orders'][0]['items'][0]
        self.assertEqual((item['status'], 'recordId' in item), ('found', False))
        with self.assertRaises(ValidationError): self.act('found', personId=pid, itemId=ys, recordId=None)
        self.act('found', personId=pid, itemId=ys, recordId=self.a)   # 之后入库关联上
        item = self.doc()['people'][0]['orders'][0]['items'][0]
        self.assertEqual((item['status'], item['recordId']), ('found', self.a))
        with self.assertRaises(ValidationError): self.act('found', personId=pid, itemId=ys, recordId=self.b)
        # 只记找到的那张取消：回到待找，不留 lastRecordId
        self.act('found', personId=pid, itemId=pink, recordId='')
        self.act('unlink', personId=pid, itemId=pink)
        item = self.doc()['people'][0]['orders'][0]['items'][1]
        self.assertEqual((item['status'], 'lastRecordId' in item), ('wanted', False))

    def test_picked_albums_and_add_items(self):
        hit = {'title': 'Loveless', 'artist': 'My Bloody Valentine', 'albumId': 'ffffffff-ffff-ffff-ffff-ffffffffffff', 'source': 'musicbrainz',
               'year': '1991', 'cover': 'https://coverartarchive.org/release-group/ffffffff-ffff-ffff-ffff-ffffffffffff/front-250'}
        self.act('new_order', customer={'name': '小林'}, order={}, items=[hit])
        pid = self.doc()['people'][0]['id']; o = self.doc()['people'][0]['orders'][0]
        self.assertEqual({k: o['items'][0][k] for k in hit}, hit)
        self.act('add_items', personId=pid, orderId=o['id'], items=[{'title': 'Ys', 'artist': 'Joanna Newsom'}, {**hit, 'title': 'Isn’t Anything'}])
        items = self.doc()['people'][0]['orders'][0]['items']
        self.assertEqual([i['title'] for i in items], ['Loveless', 'Ys', 'Isn’t Anything'])
        self.assertNotIn('cover', items[1])
        # 编辑只改文字，专辑 id 与封面保留
        self.act('save_item', personId=pid, orderId=o['id'], item={'id': items[0]['id'], 'title': 'Loveless', 'artist': 'MBV', 'requirement': '日版'})
        self.assertEqual((self.doc()['people'][0]['orders'][0]['items'][0]['albumId'], self.doc()['people'][0]['orders'][0]['items'][0]['requirement']), ('ffffffff-ffff-ffff-ffff-ffffffffffff', '日版'))
        for bad in ({**hit, 'source': 'x'}, {**hit, 'cover': 'http://a/b.jpg'}):
            with self.assertRaises(ValidationError): self.act('add_items', personId=pid, orderId=o['id'], items=[bad])
        with self.assertRaises(ValidationError): self.act('add_items', personId=pid, orderId=o['id'], items=[])

    def test_my_wanted_list(self):
        hit = {'title': 'Loveless', 'artist': 'My Bloody Valentine', 'albumId': 'ffffffff-ffff-ffff-ffff-ffffffffffff', 'source': 'musicbrainz'}
        self.act('add_items', personId='me', orderId='me', items=[hit, {'title': 'Ys', 'artist': 'Joanna Newsom'}])
        mine = self.doc()['mine']
        self.assertEqual(([i['title'] for i in mine], self.doc()['people']), (['Loveless', 'Ys'], []))
        self.act('save_item', personId='me', orderId='me', item={'id': mine[1]['id'], 'title': 'Ys', 'artist': 'JN', 'note': '要黑胶'})
        self.act('found', personId='me', itemId=mine[0]['id'], recordId=self.a)
        self.assertEqual((self.doc()['mine'][0]['status'], self.doc()['mine'][0]['recordId']), ('found', self.a))
        # 自己想要的不挡上架；已关联的副本不能再给客户
        self.store.bulk({'action': 'list', 'ids': [self.a]})
        pid, o = self.order({'name': '小林'})
        with self.assertRaises(ValidationError): self.act('found', personId=pid, itemId=o['items'][0]['id'], recordId=self.a)
        self.act('unlink', personId='me', itemId=mine[0]['id'])
        self.act('delete_item', personId='me', itemId=mine[1]['id'])
        self.assertEqual([(i['title'], i['status']) for i in self.doc()['mine']], [('Loveless', 'wanted')])
        # 'me' 只用于条目操作
        with self.assertRaises(ValidationError): self.act('delete_person', personId='me')
        with self.assertRaises(ValidationError): self.act('add_items', personId='me', orderId='me', items=[])

    def test_found_blocks_listing_and_unlink(self):
        pid, o = self.order({'name': '小林'})
        items = [i['id'] for i in o['items']]
        self.act('found', personId=pid, itemId=items[0], recordId=self.a)
        self.assertEqual(self.doc()['people'][0]['orders'][0]['items'][0]['status'], 'found')
        with self.assertRaises(ValidationError): self.act('found', personId=pid, itemId=items[1], recordId=self.a)
        with self.assertRaisesRegex(ValidationError, '小林'): self.store.bulk({'action': 'list', 'ids': [self.a]})
        self.act('unlink', personId=pid, itemId=items[0])
        unlinked = self.doc()['people'][0]['orders'][0]['items'][0]
        self.assertEqual((unlinked['status'], unlinked.get('recordId'), unlinked['lastRecordId']), ('wanted', None, self.a))   # 记住上次那张，方便找回
        self.act('found', personId=pid, itemId=items[0], recordId=self.a)
        self.assertNotIn('lastRecordId', self.doc()['people'][0]['orders'][0]['items'][0])
        self.act('unlink', personId=pid, itemId=items[0])
        self.store.bulk({'action': 'list', 'ids': [self.a]})
        with self.assertRaisesRegex(ValidationError, '已上架'):
            self.act('found', personId=pid, itemId=items[0], recordId=self.a)

    def test_deliver_deposit_per_order_and_cancel(self):
        pid, o1 = self.order({'name': '小林'}, titles=(('Ys', ''),))
        _, o2 = self.order({'id': pid}, deposit='20', titles=(('Pink', ''), ('Heaven', '')))
        self.act('found', personId=pid, itemId=o1['items'][0]['id'], recordId=self.a)
        self.act('found', personId=pid, itemId=o2['items'][0]['id'], recordId=self.b)
        # 一单交付两次委托的专辑：两份定金都抵
        sale = self.store.sell({'ids': [self.a, self.b], 'prices': {self.a: '150', self.b: '90'}, 'fees': '0',
                                'date': '2026-09-08', 'channel': '私人', 'address': '小林', 'reservation': pid})['id']
        orders = self.doc()['people'][0]['orders']
        self.assertEqual([[i['status'] for i in o['items']] for o in orders], [['delivered'], ['delivered', 'wanted']])
        self.assertEqual([o.get('depositSaleId') for o in orders], [sale, sale])
        s = next(x for x in self.store.state()['sales'] if x['id'] == sale)
        self.assertEqual((s['gross'], s['reservation']['deposit']), ('240.00', '70.00'))
        with self.assertRaises(ValidationError): self.act('delete_order', personId=pid, orderId=o2['id'])
        with self.assertRaises(ValidationError): self.act('delete_person', personId=pid)
        # 已抵扣的定金不再改
        self.act('save_order', personId=pid, order={'id': o2['id'], 'due': '', 'deposit': '99', 'note': ''})
        self.assertEqual(self.doc()['people'][0]['orders'][1]['deposit'], '20.00')
        self.store.sale_action({'id': sale, 'action': 'cancel'})
        orders = self.doc()['people'][0]['orders']
        self.assertEqual([[i['status'] for i in o['items']] for o in orders], [['found'], ['found', 'wanted']])
        self.assertEqual([o.get('depositSaleId') for o in orders], [None, None])

    def test_deposit_per_album(self):
        # 新委托逐张填定金，没定价的空着；只交付其中一张时只抵这一张（加旧版整次定金）
        self.act('new_order', customer={'name': '小林'}, order={'deposit': '5'},
                 items=[{'title': 'Ys', 'deposit': '30'}, {'title': 'Pink', 'deposit': ''}, {'title': 'Heaven', 'deposit': '12.5'}])
        pid = self.doc()['people'][0]['id']
        o = self.doc()['people'][0]['orders'][0]
        ys, pink, heaven = o['items']
        self.assertEqual((ys['deposit'], 'deposit' in pink, heaven['deposit']), ('30.00', False, '12.50'))
        with self.assertRaisesRegex(ValidationError, '定金'):
            self.act('new_order', customer={'id': pid}, order={}, items=[{'title': 'A', 'deposit': '-1'}])
        # 编辑委托时补定 / 清空某张；编辑条目时也能改
        self.act('save_order', personId=pid, order={'id': o['id'], 'due': '', 'deposit': '5', 'note': '',
                                                    'deposits': {pink['id']: '20', heaven['id']: ''}})
        self.act('save_item', personId=pid, orderId=o['id'], item={'id': ys['id'], 'title': 'Ys', 'artist': '', 'deposit': '40'})
        items = self.doc()['people'][0]['orders'][0]['items']
        self.assertEqual([i.get('deposit') for i in items], ['40.00', '20.00', None])
        with self.assertRaises(ValidationError):
            self.act('save_order', personId=pid, order={'id': o['id'], 'deposits': {'f' * 32: '1'}})
        self.act('found', personId=pid, itemId=ys['id'], recordId=self.a)
        sale = self.store.sell({'ids': [self.a], 'prices': {self.a: '150'}, 'fees': '0', 'date': '2026-09-08',
                                'channel': '私人', 'address': '小林', 'reservation': pid})['id']
        s = next(x for x in self.store.state()['sales'] if x['id'] == sale)
        self.assertEqual(s['reservation']['deposit'], '45.00')
        # 已交付的那张定金不再改；撤销后可以改
        self.act('save_item', personId=pid, orderId=o['id'], item={'id': ys['id'], 'title': 'Ys', 'artist': '', 'deposit': '1'})
        self.assertEqual(self.doc()['people'][0]['orders'][0]['items'][0]['deposit'], '40.00')
        self.store.sale_action({'id': sale, 'action': 'cancel'})
        self.act('save_item', personId=pid, orderId=o['id'], item={'id': ys['id'], 'title': 'Ys', 'artist': '', 'deposit': '1'})
        self.assertEqual(self.doc()['people'][0]['orders'][0]['items'][0]['deposit'], '1.00')
        # 自己想要的没有定金
        self.act('add_items', personId='me', orderId='me', items=[{'title': 'Moon', 'deposit': '9'}])
        self.assertNotIn('deposit', self.doc()['mine'][0])

    def test_price_and_estimated_fees(self):
        # 价格只给定金占一部分的专辑填；费用是预估；旧版客户端不带这些键时原样保留
        self.act('new_order', customer={'name': '小林'}, order={}, items=[{'title': 'Ys', 'deposit': '20'}])
        person = self.doc()['people'][0]
        pid, oid, iid = person['id'], person['orders'][0]['id'], person['orders'][0]['items'][0]['id']
        item = lambda: self.doc()['people'][0]['orders'][0]['items'][0]
        save = lambda **kw: self.act('save_item', personId=pid, orderId=oid,
                                     item={'id': iid, 'title': 'Ys', 'artist': '', **kw})
        save(price='120', postage='12', packing='')
        self.assertEqual((item()['price'], item()['deposit'], item()['postage'], 'packing' in item()),
                         ('120.00', '20.00', '12.00', False))
        save(deposit='30')   # 旧版客户端
        self.assertEqual((item()['price'], item()['postage'], item()['deposit']), ('120.00', '12.00', '30.00'))
        with self.assertRaisesRegex(ValidationError, '定金不能超过价格'): save(price='10')
        with self.assertRaisesRegex(ValidationError, '定金不能超过价格'):
            self.act('save_order', personId=pid, order={'id': oid, 'deposits': {iid: '121'}})
        with self.assertRaisesRegex(ValidationError, '寄出运费'): save(postage='-1')
        self.act('found', personId=pid, itemId=iid, recordId=self.a)
        self.store.sell({'ids': [self.a], 'gross': '120', 'fees': '0', 'date': '2026-09-08',
                         'channel': '私人', 'reservation': pid})
        save(price='500', postage='')   # 交付后不再改
        self.assertEqual((item()['price'], item()['postage']), ('120.00', '12.00'))
        self.act('add_items', personId='me', orderId='me', items=[{'title': 'Moon', 'price': '9'}])
        self.assertNotIn('price', self.doc()['mine'][0])

    def test_deliver_requires_found_item_and_rolls_back(self):
        pid, _ = self.order({'name': '小林'})
        with self.assertRaises(ValidationError):
            self.store.sell({'ids': [self.a], 'gross': '150', 'fees': '0', 'date': '2026-09-08', 'reservation': pid})
        self.assertEqual(self.store.state()['sales'], [])
        self.assertEqual(next(r for r in self.store.state()['records'] if r['id'] == self.a)['status'], 'domestic')

    def test_legacy_person_becomes_one_order(self):
        pid, iid = 'a' * 32, 'b' * 32
        legacy = {'revision': 3, 'people': [
            {'id': pid, 'name': '小林', 'due': '2026-12-20', 'deposit': '50.00', 'note': '老客', 'createdAt': 't',
             'items': [{'id': iid, 'artist': '', 'title': 'Ys', 'requirement': '', 'note': '', 'status': 'wanted'}]},
            {'id': 'c' * 32, 'name': '空的', 'due': '', 'deposit': '0.00', 'note': '', 'createdAt': 't', 'items': []}]}
        with closing(self.store.connect()) as db, db:
            db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', ('reservations-v1', json.dumps(legacy)))
        self.act('found', personId=pid, itemId=iid, recordId=self.a)
        people = self.doc()['people']
        self.assertEqual((people[0]['note'], len(people[0]['orders']), people[1]['orders']), ('老客', 1, []))
        o = people[0]['orders'][0]
        self.assertEqual((o['id'], o['due'], o['deposit'], o['items'][0]['status']), (pid, '2026-12-20', '50.00', 'found'))
        self.assertNotIn('items', people[0])


if __name__ == '__main__':
    unittest.main()
