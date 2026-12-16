"""运输批次号与副本编号（2026-12-10）：打包运输时按发货日期定批次、批内按艺人排序编号，只增不减。"""
import tempfile, unittest
from pathlib import Path
from domain import ValidationError, batch_code
from storage import Store
from tests.test_ledger import FakeRates


class CopyLabelTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.store = Store(Path(self.tmp.name) / 'db.sqlite3', FakeRates({'2026-09-07': '4.8', '2026-12-09': '4.6'}))

    def tearDown(self): self.tmp.cleanup()

    def buy(self, artist='艺人', **kw):
        d = {'title': '专辑', 'artist': artist, 'date': '2026-09-07', 'price': '2000', 'currency': 'JPY', **kw}
        return self.store.save(d)['ids'][0]

    def record(self, id): return next(r for r in self.store.state()['records'] if r['id'] == id)

    def shipment(self, id): return next(s for s in self.store.state()['shipments'] if s['id'] == id)

    def ship(self, ids, date='2026-12-09'):
        return self.store.ship({'ids': ids, 'method': 'EMS', 'cost': '30', 'date': date})['id']

    def test_batch_from_ship_date_and_sorted_by_artist(self):
        c, a, b = self.buy('Cocco'), self.buy('aiko'), self.buy('Bonnie Pink')
        sid = self.ship([c, a, b])
        self.assertEqual(self.shipment(sid)['batch'], '261209')
        self.assertEqual([self.record(x)['label'] for x in (a, b, c)], ['261209-01', '261209-02', '261209-03'])
        self.assertEqual([i['recordId'] for i in self.shipment(sid)['items']], [a, b, c])

    def test_second_batch_same_day_gets_letter(self):
        first, second, third = self.buy(), self.buy(), self.buy()
        self.ship([first]); s2 = self.ship([second]); s3 = self.ship([third])
        self.assertEqual(self.record(second)['label'], '261209B-01')
        self.assertEqual(self.shipment(s3)['batch'], '261209C')
        self.assertEqual(batch_code('2026-12-09', {'261209', *(f'261209{c}' for c in 'BCDEFGH')}), '261209J')   # 跳过 I

    def test_added_copies_continue_and_removed_numbers_retire(self):
        a, b, c = self.buy('a'), self.buy('b'), self.buy('c')
        sid = self.ship([a, b])
        self.store.update_shipment({'id': sid, 'remove': [b]})
        self.assertNotIn('label', self.record(b))
        self.store.update_shipment({'id': sid, 'add': [c, b]})
        self.assertEqual(self.record(b)['label'], '261209-03')   # 02 作废，不重用
        self.assertEqual(self.record(c)['label'], '261209-04')

    def test_date_change_keeps_suffix_and_reserves_old_batch(self):
        a,b,c,d,e = [self.buy(x) for x in 'abcde']
        sid = self.ship([a,b])
        self.ship([c], '2026-09-07')
        self.store.update_shipment({'id':sid, 'date':'2026-09-07', 'remove':[a], 'add':[d]})
        self.assertNotIn('label', self.record(a))
        self.assertEqual(self.shipment(sid)['batch'], '260907B')
        self.assertEqual([self.record(x)['label'] for x in (b,d)], ['260907B-02','260907B-03'])
        self.assertEqual(self.shipment(self.ship([e]))['batch'], '261209B')
        self.store.update_shipment({'id':sid, 'date':'2026-12-09'})
        self.assertEqual(self.record(b)['label'], '261209-02')

    def test_same_date_repairs_only_selected_mismatch_without_repricing(self):
        a,b = self.buy(), self.buy()
        sid = self.ship([a])
        self.ship([b])
        with self.store.connect() as db:
            s=self.store.get(db,'shipments',sid)
            s['date']='2026-12-17'
            self.store.put(db,'shipments',s)
        before=self.record(a)
        self.store.update_shipment({'id':sid,'date':s['date']})
        self.assertEqual(self.record(a)['label'],'261217-01')
        self.assertGreater(self.record(a)['revision'],before['revision'])
        self.assertEqual(self.record(a)['fees'],before['fees'])
        self.assertEqual(self.record(b)['label'],'261209B-01')
        again=self.record(a)
        self.store.update_shipment({'id':sid,'date':s['date']})
        self.assertEqual(self.record(a),again)

    def test_date_change_does_not_restore_detached_copy_until_undo(self):
        a=self.buy(); sid=self.ship([a])
        self.store.shipment_action({'id':sid,'action':'arrive','date':'2026-12-20'})
        self.store.bulk({'action':'to_overseas','ids':[a]})
        self.store.update_shipment({'id':sid,'date':'2026-09-07'})
        self.assertNotIn('label',self.record(a))
        self.store.bulk({'action':'undo_to_overseas','ids':[a]})
        self.assertEqual(self.record(a)['label'],'260907-01')

    def test_cancel_drops_labels_but_keeps_batch_reserved(self):
        a, b = self.buy(), self.buy()
        sid = self.ship([a])
        self.store.shipment_action({'id': sid, 'action': 'cancel'})
        self.assertNotIn('label', self.record(a))
        self.ship([b])
        self.assertEqual(self.record(b)['label'], '261209B-01')

    def test_label_survives_arrival_and_cannot_be_edited(self):
        a = self.buy(); sid = self.ship([a])
        self.store.shipment_action({'id': sid, 'action': 'arrive', 'date': '2026-12-20'})
        r = self.record(a)
        self.store.save({'id': a, 'revision': r['revision'], 'label': 'X', 'note': '改备注'})
        self.assertEqual(self.record(a)['label'], '261209-01')
        self.assertNotIn('label', self.record(self.buy(label='X')))

    def test_back_overseas_drops_label_and_undo_restores(self):
        a = self.buy(); sid = self.ship([a])
        self.store.shipment_action({'id': sid, 'action': 'arrive', 'date': '2026-12-20'})
        self.store.bulk({'action': 'to_overseas', 'ids': [a]})
        self.assertNotIn('label', self.record(a))
        self.store.bulk({'action': 'undo_to_overseas', 'ids': [a]})
        self.assertEqual(self.record(a)['label'], '261209-01')

    def test_old_shipment_without_batch_gets_no_labels(self):
        a, b = self.buy(), self.buy()
        sid = self.ship([a])
        with self.store.connect() as db:   # 模拟编号上线前的旧包裹
            s = self.store.get(db, 'shipments', sid); s.pop('batch'); s.pop('nextLabel'); self.store.put(db, 'shipments', s)
        self.store.update_shipment({'id': sid, 'add': [b]})
        self.assertNotIn('label', self.record(b))

    def test_rejects_non_overseas_add(self):
        a = self.buy(); c = self.buy(currency='CNY', price='100'); sid = self.ship([a])
        with self.assertRaises(ValidationError): self.store.update_shipment({'id': sid, 'add': [c]})


if __name__ == '__main__':
    unittest.main()
