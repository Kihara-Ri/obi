"""iPhone 离线操作交给服务器重放：编号与时间由操作标识和发生时刻推导（D-074）。"""
import json
from contextlib import closing
from datetime import datetime
from hashlib import sha256
from uuid import uuid4

from tests.idempotency_fixture import IdempotencyFixture, RECORD

RESERVE = '/api/reservations'


def derived(key, index):
    return sha256(f'{key}:{index}'.encode()).hexdigest()[:32]


class OfflineReplayTests(IdempotencyFixture):
    def send(self, path, body, key, at=None):
        status, _, raw = self.post(path, body, key, headers={'Operation-Time': str(at)} if at else {})
        return status, json.loads(raw)

    def test_batch_ids_and_time_come_from_the_operation(self):
        key, at = str(uuid4()), 1_780_000_000
        status, saved = self.send(RECORD, {'items': [self.copy, self.copy]}, key, at)
        self.assertEqual((status, saved['ids']), (200, [derived(key, 0), derived(key, 1)]))
        stamp = datetime.fromtimestamp(at).isoformat(timespec='seconds')
        self.assertEqual({row['createdAt'] for row in self.store.backup()['records']}, {stamp})

    def test_future_time_is_ignored(self):
        self.send(RECORD, self.copy, str(uuid4()), 9_999_999_999)
        self.assertLessEqual(self.store.backup()['records'][0]['createdAt'], datetime.now().isoformat(timespec='seconds'))

    def test_expired_receipt_never_overwrites_the_saved_copy(self):
        key = str(uuid4())
        self.send(RECORD, self.copy, key)
        with closing(self.store.connect()) as db, db:
            db.execute('DELETE FROM op_receipts')
        before = self.store.backup()['records']
        self.assertEqual(self.send(RECORD, self.copy, key)[0], 409)
        self.assertEqual(self.store.backup()['records'], before)

    def test_reused_customer_still_takes_an_id(self):
        def order(revision, key):
            return self.send(RESERVE, {'action': 'new_order', 'expectedRevision': revision, 'customer': {'name': '示例客户'},
                                       'order': {}, 'items': [{'title': '示例专辑'}]}, key)[1]
        first, second = str(uuid4()), str(uuid4())
        order(0, first)
        person = order(1, second)['people'][0]
        self.assertEqual(person['id'], derived(first, 0))
        self.assertEqual([o['id'] for o in person['orders']], [derived(first, 1), derived(second, 1)])
        self.assertEqual(person['orders'][1]['items'][0]['id'], derived(second, 2))
