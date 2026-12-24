"""售出单的定金、尾款、发货与合并发货（2026-12-24）：旧单口径不变，金额只记事实不改利润。"""
import tempfile
import unittest
from pathlib import Path

from domain import ValidationError
from storage import Store
from tests.test_ledger import FakeRates


class SaleProgressTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.store = Store(Path(self.tmp.name) / 'db.sqlite3', FakeRates({'2026-12-20': '4.8'}))
        doc = self.store.change_reservations({'action': 'new_order', 'expectedRevision': 0, 'customer': {'name': '示例客户'},
                                              'order': {}, 'items': [{'title': '委托专辑', 'deposit': '20'}]})
        self.doc = doc
        self.person = doc['people'][0]

    def tearDown(self): self.tmp.cleanup()

    def buy(self, title='专辑'):
        return self.store.save({'title': title, 'artist': '艺人', 'date': '2026-12-01', 'price': '40', 'currency': 'CNY'})['ids'][0]

    def sell(self, gross='150', n=1, **kw):
        ids = [self.buy() for _ in range(n)]
        return self.store.sell({'ids': ids, 'gross': gross, 'date': '2026-12-20', 'channel': '闲鱼', **kw})['id']

    def sale(self, sid): return next(s for s in self.store.state()['sales'] if s['id'] == sid)
    def act(self, action, **kw): return self.store.sale_action({'action': action, **kw})

    def deliver(self, **kw):
        rid = self.buy('委托专辑')
        self.store.change_reservations({'action': 'found', 'expectedRevision': self.doc['revision'], 'personId': self.person['id'],
                                        'itemId': self.person['orders'][0]['items'][0]['id'], 'recordId': rid})
        return self.store.sell({'ids': [rid], 'gross': '100', 'date': '2026-12-22', 'channel': '私人',
                                'reservation': self.person['id'], **kw})['id']

    def test_deposit_then_balance_then_ship_then_receive(self):
        sid = self.sell(deposit='40', due='2027-02-10', awaitingShip=True)
        s = self.sale(sid)
        self.assertEqual((s['deposit'], s['due'], s['awaitingShip']), ('40.00', '2027-02-10', True))
        self.assertEqual((s['items'][0]['net'], s['items'][0]['profit']), ('150.00', '110.00'))   # 定金不改利润
        with self.assertRaisesRegex(ValidationError, '发货'): self.act('receive', id=sid, date='2027-01-20')
        self.act('pay_balance', id=sid, date='2027-02-10')
        with self.assertRaisesRegex(ValidationError, '尾款'): self.act('pay_balance', id=sid, date='2027-02-10')
        self.act('ship', ids=[sid], date='2027-02-11', postage='6')
        s = self.sale(sid)
        self.assertEqual((s['balancePaid'], s['shippedDate'], s['postage']), ('2027-02-10', '2027-02-11', '6.00'))
        self.assertNotIn('awaitingShip', s); self.assertNotIn('shipGroup', s)
        self.act('receive', id=sid, date='2027-01-22')
        self.assertEqual(self.sale(sid)['status'], 'complete')

    def test_plain_sale_keeps_the_old_shape(self):
        sid = self.sell()
        for key in ('deposit', 'due', 'awaitingShip', 'shippedDate', 'buyer', 'balancePaid'): self.assertNotIn(key, self.sale(sid))
        with self.assertRaises(ValidationError): self.act('ship', ids=[sid], date='2026-12-21')
        self.act('receive', id=sid, date='2026-12-25')

    def test_terms_can_be_added_corrected_and_cleared(self):
        sid = self.sell()
        self.act('terms', id=sid, awaitingShip=True, deposit='40', due='2027-02-10', buyer=self.person['id'])
        self.assertEqual(self.sale(sid)['buyer'], {'personId': self.person['id'], 'name': '示例客户'})
        with self.assertRaisesRegex(ValidationError, '发货日期'): self.act('terms', id=sid, awaitingShip=False)
        self.act('terms', id=sid, deposit='', buyer='', awaitingShip=False, shippedDate='2026-12-21')
        s = self.sale(sid)
        self.assertEqual(s['shippedDate'], '2026-12-21')
        for key in ('deposit', 'due', 'awaitingShip', 'buyer'): self.assertNotIn(key, s)
        for bad in ({'deposit': '151'}, {'buyer': 'f' * 32}, {'awaitingShip': 'yes'}, {'due': '2/10'},
                    {'awaitingShip': False, 'shippedDate': '2026-12-19'}):
            with self.assertRaises(ValidationError): self.act('terms', id=sid, **bad)

    def test_merge_splits_postage_by_album_and_is_atomic(self):
        a = self.sell(awaitingShip=True, buyer=self.person['id'], postage='3')
        b = self.sell(gross='200', n=2, awaitingShip=True, buyer=self.person['id'])
        other = self.sell(awaitingShip=True)
        with self.assertRaisesRegex(ValidationError, '同一位客户'): self.act('ship', ids=[a, other], date='2026-12-25')
        self.assertTrue(self.sale(a)['awaitingShip'])
        self.act('ship', ids=[a, b], date='2026-12-25', postage='10')
        sa, sb = self.sale(a), self.sale(b)
        self.assertEqual((sa['postage'], sb['postage']), ('3.33', '6.67'))
        self.assertEqual(sa['shipGroup'], sb['shipGroup'])
        self.act('terms', id=a, awaitingShip=True)
        self.assertNotIn('shippedDate', self.sale(a))

    def test_delivery_ships_with_the_customers_waiting_sale(self):
        held = self.sell(gross='58', awaitingShip=True, buyer=self.person['id'])
        sid = self.deliver(postage='9', shipWith=[held], shippedDate='2026-12-23')
        s, h = self.sale(sid), self.sale(held)
        self.assertEqual((s['shippedDate'], h['shippedDate'], s['shipGroup']), ('2026-12-23', '2026-12-23', h['shipGroup']))
        self.assertEqual((s['postage'], h['postage']), ('4.50', '4.50'))
        self.assertEqual(s['reservation']['deposit'], '20.00')

    def test_failed_merge_rolls_back_the_delivery(self):
        with self.assertRaises(ValidationError): self.deliver(shipWith=[self.sell(awaitingShip=True)])
        self.assertEqual(len(self.store.state()['sales']), 1)
        item = self.store.state()['settings']['reservations-v1']['people'][0]['orders'][0]['items'][0]
        self.assertEqual(item['status'], 'found')

    def test_delivery_deposit_comes_from_the_order(self):
        sid = self.deliver(awaitingShip=True)
        with self.assertRaisesRegex(ValidationError, '以委托为准'): self.act('terms', id=sid, deposit='5')
        self.act('pay_balance', id=sid, date='2026-12-23')
        self.assertEqual(self.sale(sid)['balancePaid'], '2026-12-23')

    def test_backup_round_trip_and_bad_backup(self):
        sid = self.sell(deposit='40', due='2027-02-10', awaitingShip=True, buyer=self.person['id'])
        backup = self.store.backup()
        self.store.restore_backup(backup)
        self.assertEqual(self.sale(sid)['deposit'], '40.00')
        backup = self.store.backup(); backup['sales'][0]['deposit'] = '999'
        with self.assertRaises(ValidationError): self.store.restore_backup(backup)


if __name__ == '__main__':
    unittest.main()
