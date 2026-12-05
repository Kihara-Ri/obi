"""回滚签收：签收后误卖、退货回到国内库存的专辑不再阻止回滚；真正卖出未退或已移除的仍拦住，并点名卡住的专辑（2026-12-05）。"""
import tempfile, unittest
from pathlib import Path
from domain import ValidationError
from storage import Store
from tests.test_ledger import FakeRates


class ShipmentRollbackTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.store = Store(Path(self.tmp.name) / 'db.sqlite3', FakeRates({'2026-09-07': '4.8'}))
    def tearDown(self): self.tmp.cleanup()
    def buy(self, title='测试专辑'):
        return self.store.save({'title': title, 'artist': '艺人', 'date': '2026-09-07', 'price': '2000', 'currency': 'JPY', 'fees': '10'})['ids'][0]
    def record(self, id): return next(r for r in self.store.state()['records'] if r['id'] == id)
    def shipment(self, id): return next(s for s in self.store.state()['shipments'] if s['id'] == id)
    def arrived(self, ids):
        sid = self.store.ship({'ids': ids, 'method': 'EMS', 'cost': '30', 'date': '2026-09-07'})['id']
        self.store.shipment_action({'id': sid, 'action': 'arrive', 'date': '2026-09-18'})
        return sid
    def sell(self, ids): return self.store.sell({'ids': ids, 'gross': '160', 'fees': '10', 'date': '2026-09-19'})['id']
    def refund(self, sale, **mode):
        self.store.sale_action({'id': sale, 'action': 'refund', 'refund': '160', 'date': '2026-09-20', **mode})

    def test_sold_then_returned_can_roll_back(self):
        a, b = self.buy(), self.buy()
        sid = self.arrived([a, b])
        sale = self.sell([a])
        with self.assertRaises(ValidationError): self.store.shipment_action({'id': sid, 'action': 'undo_arrive'})
        self.refund(sale, returned=True)
        self.assertEqual(self.record(a)['status'], 'domestic')
        self.store.shipment_action({'id': sid, 'action': 'undo_arrive'})
        self.assertEqual([self.record(x)['status'] for x in (a, b)], ['transit', 'transit'])
        s = self.shipment(sid)
        self.assertEqual((s['status'], s['arrivedDate']), ('transit', ''))
        self.assertEqual(self.record(a)['shipmentId'], sid)

    def test_unshipped_refund_can_roll_back(self):
        a = self.buy(); sid = self.arrived([a])
        self.refund(self.sell([a]), unshipped=True)
        self.store.shipment_action({'id': sid, 'action': 'undo_arrive'})
        self.assertEqual(self.record(a)['status'], 'transit')

    def test_still_blocked_and_names_stuck_records(self):
        a, b, c = self.buy('留着的'), self.buy('卖掉的'), self.buy('移除的')
        sid = self.arrived([a, b, c])
        self.sell([b])
        self.store.bulk({'ids': [c], 'action': 'delete'})
        with self.assertRaises(ValidationError) as ctx: self.store.shipment_action({'id': sid, 'action': 'undo_arrive'})
        msg = str(ctx.exception)
        self.assertIn('《卖掉的》（售出中）', msg); self.assertIn('《移除的》（回收站）', msg); self.assertNotIn('留着的', msg)
        self.assertEqual(self.shipment(sid)['status'], 'arrived')
        self.assertEqual(self.record(a)['status'], 'domestic')

    def test_sold_but_kept_refund_still_blocks(self):
        # 旧版「仅退款，买家留着专辑」：专辑仍挂在交易上，不能回到在途
        a = self.buy(); sid = self.arrived([a])
        self.refund(self.sell([a]))
        with self.assertRaises(ValidationError): self.store.shipment_action({'id': sid, 'action': 'undo_arrive'})


if __name__ == '__main__':
    unittest.main()
