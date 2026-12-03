"""逐件定价与共享费用分摊（2026-12-03）：合单售出每张各有成交价，平台扣费 / 寄出运费 / 打包费
整单共享、按张数平摊；海外运回国内的打包费与运费一样按张数平摊进成本。尾差保证总额不变。"""
import tempfile, unittest
from decimal import Decimal
from pathlib import Path
from domain import ValidationError
from storage import Store
from tests.test_ledger import FakeRates


class SalePricingTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.store = Store(Path(self.tmp.name) / 'db.sqlite3', FakeRates({'2026-09-07': '4.8'}))

    def tearDown(self): self.tmp.cleanup()

    def buy(self, **kw):
        d = {'title': '专辑', 'artist': '艺人', 'date': '2026-09-07', 'price': '100', 'currency': 'CNY', **kw}
        return self.store.save(d)['ids'][0]

    def state(self): return self.store.state()
    def sale(self, sid): return next(s for s in self.state()['sales'] if s['id'] == sid)
    def sh(self, sid): return next(s for s in self.state()['shipments'] if s['id'] == sid)
    def rec(self, rid): return next(r for r in self.state()['records'] if r['id'] == rid)

    def total(self, items, key): return sum(Decimal(i.get(key) or 0) for i in items)

    # ── 售出 ──
    def test_each_item_keeps_its_own_price_and_shares_costs_evenly(self):
        a, b, c = self.buy(), self.buy(), self.buy()
        sid = self.store.sell({'ids': [a, b, c], 'prices': {a: '200', b: '150', c: '80'},
                               'fees': '0', 'postage': '9', 'packing': '2', 'date': '2026-09-07'})['id']
        s = self.sale(sid)
        self.assertEqual(s['gross'], '430.00')
        self.assertEqual([i['gross'] for i in s['items']], ['200.00', '150.00', '80.00'])
        self.assertEqual([i['postage'] for i in s['items']], ['3.00', '3.00', '3.00'])
        self.assertEqual(self.total(s['items'], 'packing'), Decimal('2.00'))
        self.assertEqual(s['packing'], '2.00')
        # 到手 = 成交 − 扣费 − 运费 − 打包费
        self.assertEqual(self.total(s['items'], 'net'), Decimal('430') - 9 - 2)
        self.assertEqual(s['items'][0]['net'], money(200 - 3 - Decimal(s['items'][0]['packing'])))

    def test_prices_must_cover_every_album(self):
        a, b = self.buy(), self.buy()
        with self.assertRaises(ValidationError):
            self.store.sell({'ids': [a, b], 'prices': {a: '10'}, 'date': '2026-09-07'})
        with self.assertRaises(ValidationError):
            self.store.sell({'ids': [a, b], 'prices': {a: '10', b: '-1'}, 'date': '2026-09-07'})

    def test_jpy_prices_keep_total_after_conversion(self):
        a, b, c = self.buy(), self.buy(), self.buy()
        sid = self.store.sell({'ids': [a, b, c], 'currency': 'JPY', 'prices': {a: '1001', b: '1001', c: '999'},
                               'packing': '100', 'date': '2026-09-07'})['id']
        s = self.sale(sid)
        self.assertEqual(s['grossOriginal'], '3001.00')
        self.assertEqual([i['grossOriginal'] for i in s['items']], ['1001.00', '1001.00', '999.00'])
        self.assertEqual(self.total(s['items'], 'gross'), Decimal(s['gross']))  # 144.05 折算总额不变
        self.assertEqual(s['packingOriginal'], '100.00')
        self.assertEqual(self.total(s['items'], 'packing'), Decimal(s['packing']))

    def test_legacy_total_gross_still_splits_evenly(self):
        a, b = self.buy(), self.buy()
        sid = self.store.sell({'ids': [a, b], 'gross': '101', 'date': '2026-09-07'})['id']
        self.assertEqual([i['gross'] for i in self.sale(sid)['items']], ['50.50', '50.50'])

    def test_edit_prices_and_packing(self):
        a, b = self.buy(), self.buy()
        sid = self.store.sell({'ids': [a, b], 'gross': '300', 'postage': '6', 'date': '2026-09-07'})['id']
        self.store.update_sale({'id': sid, 'prices': {a: '220', b: '90'}, 'packing': '3'})
        s = self.sale(sid)
        self.assertEqual(s['gross'], '310.00')
        self.assertEqual([i['gross'] for i in s['items']], ['220.00', '90.00'])
        self.assertEqual([i['postage'] for i in s['items']], ['3.00', '3.00'])
        self.assertEqual([i['packing'] for i in s['items']], ['1.50', '1.50'])
        self.assertEqual([i['net'] for i in s['items']], ['215.50', '85.50'])
        # 只改费用不动成交价
        self.store.update_sale({'id': sid, 'prices': {a: '220', b: '90'}, 'packing': '0'})
        self.assertEqual(self.sale(sid)['gross'], '310.00')

    def test_old_sale_without_packing_reads_as_zero(self):
        a = self.buy()
        sid = self.store.sell({'ids': [a], 'gross': '100', 'postage': '5', 'date': '2026-09-07'})['id']
        with self.store.connect() as db:
            s = self.store.get(db, 'sales', sid)
            s.pop('packing'); [i.pop('packing') for i in s['items']]
            self.store.put(db, 'sales', s)
        self.assertEqual(self.sale(sid)['items'][0]['net'], '95.00')
        self.store.update_sale({'id': sid, 'fees': '1'})
        self.assertEqual(self.sale(sid)['items'][0]['net'], '94.00')

    def test_unshipped_refund_clears_packing_and_undo_restores(self):
        a = self.buy()
        sid = self.store.sell({'ids': [a], 'gross': '100', 'packing': '4', 'date': '2026-09-07'})['id']
        self.store.sale_action({'id': sid, 'action': 'refund', 'refund': '100', 'unshipped': True, 'date': '2026-09-08'})
        self.assertEqual(self.sale(sid)['packing'], '0.00')
        self.store.sale_action({'id': sid, 'action': 'undo_refund'})
        self.assertEqual(self.sale(sid)['items'][0]['packing'], '4.00')

    # ── 海外运回国内 ──
    def test_shipment_packing_splits_into_cost(self):
        a, b, c = (self.buy(currency='JPY', price='1000') for _ in range(3))
        sid = self.store.ship({'ids': [a, b, c], 'method': 'EMS', 'cost': '30', 'packing': '10', 'date': '2026-09-07'})['id']
        s = self.sh(sid)
        self.assertEqual((s['cost'], s['packing']), ('30.00', '10.00'))
        self.assertEqual(self.total(s['items'], 'packing'), Decimal('10.00'))
        fees = [Decimal(self.rec(x)['fees']) for x in (a, b, c)]
        self.assertEqual(sum(fees), Decimal('40.00'))
        # 加一张：总额不变重新平摊；撤销：全部扣回
        d = self.buy(currency='JPY', price='1000')
        self.store.update_shipment({'id': sid, 'add': [d]})
        self.assertEqual([i['packing'] for i in self.sh(sid)['items']], ['2.50'] * 4)
        self.assertEqual(sum(Decimal(self.rec(x)['fees']) for x in (a, b, c, d)), Decimal('40.00'))
        self.store.update_shipment({'id': sid, 'packing': '0'})
        self.assertEqual(sum(Decimal(self.rec(x)['fees']) for x in (a, b, c, d)), Decimal('30.00'))
        self.store.shipment_action({'id': sid, 'action': 'cancel'})
        self.assertEqual([self.rec(x)['fees'] for x in (a, b, c, d)], ['0.00'] * 4)

    def test_jpy_shipment_packing_converts(self):
        a, b = self.buy(currency='JPY', price='1000'), self.buy(currency='JPY', price='1000')
        sid = self.store.ship({'ids': [a, b], 'method': 'EMS', 'currency': 'JPY', 'cost': '1000',
                               'packing': '201', 'date': '2026-09-07'})['id']
        s = self.sh(sid)
        self.assertEqual((s['packingOriginal'], s['packing']), ('201.00', '9.65'))
        self.assertEqual([i['packingOriginal'] for i in s['items']], ['100.50', '100.50'])
        self.assertEqual(self.total(s['items'], 'packing'), Decimal('9.65'))
        self.assertEqual(sum(Decimal(self.rec(x)['fees']) for x in (a, b)), Decimal('57.65'))

    def test_dropping_old_item_without_packing(self):
        a, b = self.buy(currency='JPY', price='1000'), self.buy(currency='JPY', price='1000')
        sid = self.store.ship({'ids': [a, b], 'method': 'EMS', 'cost': '30', 'date': '2026-09-07'})['id']
        with self.store.connect() as db:
            s = self.store.get(db, 'shipments', sid)
            for i in s['items']: i.pop('packing'); i.pop('packingOriginal')
            s.pop('packing'); self.store.put(db, 'shipments', s)
        self.store.update_shipment({'id': sid, 'remove': [b]})
        self.assertEqual((self.rec(a)['fees'], self.rec(b)['fees']), ('30.00', '0.00'))


def money(v): return str(Decimal(v).quantize(Decimal('.01')))


if __name__ == '__main__':
    unittest.main()
