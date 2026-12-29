"""收货后的退款与退货，以及副本的流转记录（2026-12-29）。"""
from domain import ValidationError
from server.mcp.mcp_ledger_reads import settled
from tests.test_sale_undo_refund import UndoRefundTest as Base


class AfterSaleRefundTest(Base):
    def received(self):
        id = self.buy(); sid = self.sell([id])
        self.store.sale_action({'id': sid, 'action': 'receive', 'date': '2026-09-20'})
        return id, sid

    def refund(self, sid, **fields):
        self.store.sale_action({'id': sid, 'action': 'refund', 'date': '2026-11-02', 'refund': '160', **fields})

    def test_return_after_receipt(self):
        id, sid = self.received()   # 成本 106，到手 150
        self.refund(sid, returned=True, returnPostage='12')
        s = self.sale(sid); item = s['items'][0]; r = self.record(id)
        self.assertEqual((s['status'], s['receivedDate'], s['refundDate']), ('returned', '2026-09-20', '2026-11-02'))
        self.assertEqual((r['status'], 'saleId' in r), ('domestic', False))
        self.assertEqual((item['net'], item['profit'], item['netBefore'], item['profitBefore']), ('-22.00', '-22.00', '150.00', '44.00'))
        self.sell([id])   # 退回来还能再卖
        with self.assertRaises(ValidationError): self.store.sale_action({'id': sid, 'action': 'undo_refund'})

    def test_partial_refund_keeps_the_copy_sold(self):
        id, sid = self.received()
        self.refund(sid, refund='20')
        s = self.sale(sid); r = self.record(id)
        self.assertEqual((s['status'], r['status'], r['saleId']), ('refunded', 'sold', sid))
        self.assertEqual((s['items'][0]['profit'], s['items'][0]['profitBefore']), ('24.00', '44.00'))

    def test_undo_goes_back_to_sold(self):
        for fields in ({'returned': True, 'returnPostage': '3'}, {'refund': '20'}):
            id, sid = self.received(); before = self.sale(sid)
            self.refund(sid, **fields)
            self.store.sale_action({'id': sid, 'action': 'undo_refund'})
            self.assertEqual(self.sale(sid)['status'], 'complete')
            self.assertEqual(self.sale(sid)['receivedDate'], before['receivedDate'])
            self.assertEqual(self.sale(sid)['items'][0]['profit'], '44.00')
            self.assertNotIn('netBefore', self.sale(sid)['items'][0])
            self.assertEqual((self.record(id)['status'], self.record(id)['saleId']), ('sold', sid))

    def test_rejects_unshipped_early_date_and_repeat(self):
        _, sid = self.received()
        for bad in ({'unshipped': True}, {'returned': True, 'date': '2026-09-19'}, {'refund': '160.01'}):
            with self.assertRaises(ValidationError): self.refund(sid, **bad)
        self.assertEqual(self.sale(sid)['status'], 'complete')
        self.refund(sid, refund='20')
        with self.assertRaises(ValidationError): self.refund(sid, refund='20')

    def test_profit_lands_in_both_months(self):
        _, sid = self.received()
        self.refund(sid, returned=True, returnPostage='12')
        rows = [(day, [tuple(map(str, x)) for x in amounts]) for day, amounts in settled(self.sale(sid))]
        self.assertEqual(rows, [('2026-09-20', [('150.00', '44.00')]), ('2026-11-02', [('-172.00', '-66.00')])])

    def test_moves_follow_the_audit(self):
        id = self.buy()
        bulk = lambda action: self.store.bulk({'action': action, 'ids': [id]})
        self.assertNotIn('moves', self.record(id))
        for action in ('to_domestic', 'undo_to_domestic', 'delete', 'restore', 'to_domestic'): bulk(action)
        moves = self.record(id)['moves']
        self.assertEqual([(m['kind'], m.get('undone', False)) for m in moves], [('domestic', True), ('trash', True), ('domestic', False)])
        sid = self.sell([id])
        self.refund(sid, returned=True); self.store.sale_action({'id': sid, 'action': 'undo_refund'})
        self.assertEqual(self.record(id)['moves'][-1], {'kind': 'returned', 'at': '2026-11-02', 'undone': True, 'of': sid})

    def test_moves_keep_a_reversed_arrival(self):
        id = self.buy()
        pid = self.store.ship({'ids': [id], 'method': 'EMS', 'cost': '10', 'date': '2026-09-08'})['id']
        self.store.shipment_action({'id': pid, 'action': 'arrive', 'date': '2026-09-15'})
        self.store.shipment_action({'id': pid, 'action': 'undo_arrive'})
        self.assertEqual(self.record(id)['moves'], [{'kind': 'arrived', 'at': '2026-09-15', 'undone': True, 'of': pid}])


del Base

if __name__ == '__main__':
    import unittest
    unittest.main()
