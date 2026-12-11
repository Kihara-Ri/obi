"""经服务器 HTTP 分发验证写入、重放和事务边界，账本只建在临时目录。"""
import io
import json
import threading
import zipfile
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
from unittest.mock import patch
from uuid import uuid4

from domain import ValidationError
from server import Services, archive, make_handler, routes
from storage import Store
from tests.idempotency_fixture import IdempotencyFixture, RECORD, SAMPLE


class IdempotencyTests(IdempotencyFixture):
    def test_add_retry_and_reuse_conflicts(self):
        key = str(uuid4())
        result = self.assert_replays(RECORD, self.copy, key)
        self.handler = make_handler(Services(store=Store(self.store.path), auth=self.auth))
        self.assertEqual(json.loads(self.post(RECORD, self.copy, key)[2]), result)
        for path, body in ((RECORD, {**self.copy, 'price': '200'}),
                           (RECORD, json.dumps(self.copy).encode() + b' '),
                           ('/api/records/metadata', self.copy)):
            status, _, raw = self.post(path, body, key)
            self.assertEqual((status, json.loads(raw)),
                             (422, {'error': '同一操作标识对应了不同的请求'}))
        self.assertEqual(len(self.store.backup()['records']), 1)
        self.assertEqual(self.post(RECORD, self.copy, key, authenticated=False)[0], 401)

    def test_invalid_and_absent_key(self):
        for key in ('', 'invalid', uuid4().hex, '{' + str(uuid4()) + '}'):
            self.assertEqual(self.post(RECORD, self.copy, key)[0], 400)
        self.assertEqual(self.post('/api/logout', {}, str(uuid4()))[0], 400)
        for _ in range(2):
            self.assertEqual(self.post(RECORD, self.copy)[0], 200)
        self.assertEqual(len(self.store.backup()['records']), 2)
        with closing(self.store.connect()) as db:
            self.assertEqual(db.execute('SELECT COUNT(*) FROM op_receipts').fetchone()[0], 0)

    def test_error_rolls_back_receipt_and_all_batch_writes(self):
        key = str(uuid4())
        invalid = {**self.copy, 'photos': ['无效照片']}
        self.assertEqual(self.post(RECORD, {'items': [self.copy, invalid]}, key)[0], 400)
        self.assertIsNone(self.store.operation_receipt(key))
        with patch.object(self.store, 'put', side_effect=OSError('模拟事务内写入失败')):
            self.assertEqual(self.post(RECORD, self.copy, key)[0], 500)
        self.assertIsNone(self.store.operation_receipt(key))
        self.assertEqual(self.store.backup()['records'], [])
        self.assert_replays(RECORD, {'items': [self.copy, self.copy]}, key)
        self.assertEqual(len(self.store.backup()['records']), 2)

    def test_response_save_failure_keeps_committed_placeholder(self):
        key = str(uuid4())
        with patch.object(self.store, 'save_operation_response', side_effect=OSError('模拟响应保存失败')):
            self.assertEqual(self.post(RECORD, self.copy, key)[0], 500)
        self.assertEqual(self.store.operation_receipt(key)['status'], 0)
        status, headers, raw = self.post(RECORD, self.copy, key)
        self.assertEqual((status, json.loads(raw)), (200, {'ok': True, 'replayed': True}))
        self.assertEqual(headers['Idempotent-Replay'], 'true')
        self.assertEqual(len(self.store.backup()['records']), 1)

    def test_competing_executor_replays_after_rolling_back_its_own_write(self):
        key = str(uuid4())
        _, _, original = self.post(RECORD, self.copy, key)
        existing = self.store.operation_receipt(key)
        with patch.object(self.store, 'operation_receipt', side_effect=[None, existing]):
            status, headers, raw = self.post(RECORD, self.copy, key)
        self.assertEqual((status, headers['Idempotent-Replay'], raw), (200, 'true', original))
        self.assertEqual(len(self.store.backup()['records']), 1)

    def test_two_audited_transactions_cannot_report_success(self):
        def write_twice(h, svc, body):
            with closing(svc.store.connect()) as first, closing(svc.store.connect()) as second:
                for index, db in enumerate((first, first if body['reuse'] else second)):
                    with db:
                        if index and body['fail_early']:
                            raise ValidationError('第二笔写入校验失败')
                        svc.store.audit(db, '测试写入', {'index': index})
            h.send({'ok': True})

        with patch.dict(routes.POST, {RECORD: (write_twice, True, True)}):
            for reuse, fail_early in ((False, False), (True, False), (False, True)):
                with self.subTest(reuse_connection=reuse, fail_early=fail_early):
                    key, body = str(uuid4()), {'reuse': reuse, 'fail_early': fail_early}
                    before = len(self.store.backup()['audit'])
                    status, headers, raw = self.post(RECORD, body, key)
                    self.assertEqual(status, 400 if fail_early else 500, raw)
                    self.assertNotIn('Idempotent-Replay', headers)
                    self.assertEqual(self.store.operation_receipt(key)['status'], status)
                    replay_status, replay_headers, replay_body = self.post(RECORD, body, key)
                    self.assertEqual((replay_status, replay_headers['Idempotent-Replay'], replay_body),
                                     (status, 'true', raw))
                    self.assertEqual(len(self.store.backup()['audit']), before + 1)
            before = len(self.store.backup()['audit'])
            self.assertEqual(self.post(RECORD, {'reuse': True, 'fail_early': False})[0], 200)
            self.assertEqual(len(self.store.backup()['audit']), before + 2)

    def test_returned_error_is_replayed_only_if_transaction_committed(self):
        def unavailable(h, svc, body):
            with closing(svc.store.connect()) as db, db:
                svc.store.audit(db, '测试写入', {})
                if not body['commit']:
                    db.rollback()
            h.send({'error': '资料源暂不可用'}, 503)

        with patch.dict(routes.POST, {RECORD: (unavailable, True, True)}):
            for commit in (False, True):
                with self.subTest(committed=commit):
                    key, body = str(uuid4()), {'commit': commit}
                    status, headers, raw = self.post(RECORD, body, key)
                    self.assertEqual(status, 503, raw)
                    self.assertNotIn('Idempotent-Replay', headers)
                    receipt = self.store.operation_receipt(key)
                    self.assertEqual(receipt['status'] if receipt else None, 503 if commit else None)
                    replay_status, replay_headers, replay_body = self.post(RECORD, body, key)
                    self.assertEqual((replay_status, replay_headers.get('Idempotent-Replay'), replay_body),
                                     (status, 'true' if commit else None, raw))
            self.assertEqual(len(self.store.backup()['audit']), 1)

    def test_same_key_while_first_request_is_in_flight(self):
        started, resume = threading.Event(), threading.Event()
        save = self.store.save

        def paused(*args, **kwargs):
            started.set()
            if not resume.wait(5):
                raise RuntimeError('等待并发验证超时')
            return save(*args, **kwargs)

        key = str(uuid4())
        with patch.object(self.store, 'save', side_effect=paused), ThreadPoolExecutor(1) as pool:
            pending = pool.submit(self.post, RECORD, self.copy, key)
            try:
                self.assertTrue(started.wait(5))
                status, _, raw = self.post(RECORD, self.copy, key)
                self.assertEqual((status, json.loads(raw)), (409, {'error': '同一操作正在处理'}))
            finally:
                resume.set()
            first = pending.result(5)
        retry = self.post(RECORD, self.copy, key)
        self.assertEqual((retry[0], retry[2], retry[1]['Idempotent-Replay']), (200, first[2], 'true'))
        self.assertEqual(len(self.store.backup()['records']), 1)

    def test_sales_and_shipments_change_amounts_and_stock_once(self):
        domestic, overseas = self.store.save({'items': [self.copy, SAMPLE['dsotm-en'].copy()]})['ids']
        sale = self.assert_replays('/api/sales', {'ids': [domestic], 'gross': '120.50', 'fees': '2.10',
                                                'postage': '5.20', 'date': '2026-12-10'})
        package = self.assert_replays('/api/shipments', {'ids': [overseas], 'cost': '12.30', 'packing': '0.20',
                                                         'method': '示例运输', 'date': '2026-12-10'})
        state = self.store.backup()
        self.assertEqual([(s['id'], s['gross'], s['fees'], s['postage']) for s in state['sales']],
                         [(sale['id'], '120.50', '2.10', '5.20')])
        self.assertEqual([(s['id'], s['cost'], s['packing']) for s in state['shipments']],
                         [(package['id'], '12.30', '0.20')])
        self.assertEqual([(r['status'], r['fees']) for r in state['records']],
                         [('shipping', '0.00'), ('transit', '12.50')])

    def test_success_without_business_audit_still_replays(self):
        rid = self.store.save(self.copy.copy())['ids'][0]
        entry = {'id': rid, 'revision': 1, 'channel': '示例二手平台', 'url': ''}
        self.store.save_listing_details({'mode': 'list', 'entries': [entry]})
        before = self.store.backup()['audit']
        requests = {
            '/api/records/correction': {'id': rid, 'revision': 2, 'title': self.copy['title']},
            '/api/listing/details': {'mode': 'edit', 'entries': [{**entry, 'revision': 2}]},
            '/api/album-favorites': {'recordId': rid, 'liked': False},
            '/api/purchase-drafts/discard': {'id': uuid4().hex},
        }
        for path, data in requests.items():
            with self.subTest(path=path):
                self.assert_replays(path, data)
        key = str(uuid4())
        path = '/api/records/correction'
        self.assertEqual(self.post(path, {**requests[path], 'revision': 1}, key)[0], 409)
        self.assertIsNone(self.store.operation_receipt(key))
        self.assert_replays(path, requests[path], key)
        self.assertEqual(self.store.backup()['audit'], before)

    def test_expiry_and_backup_isolation(self):
        expired, active = str(uuid4()), str(uuid4())
        self.assert_replays(RECORD, self.copy, expired)
        with closing(self.store.connect()) as db, db:
            db.execute("UPDATE op_receipts SET at=datetime('now', '-30 days') WHERE key=?", (expired,))
        self.assertIsNone(self.store.operation_receipt(expired))
        self.assert_replays(RECORD, self.copy, active)
        with closing(self.store.connect()) as db:
            self.assertEqual([row['key'] for row in db.execute('SELECT key FROM op_receipts')], [active])
        backup = self.store.backup()
        self.assertNotIn('op_receipts', backup)
        blob = archive.build(self.store)
        with zipfile.ZipFile(io.BytesIO(blob)) as zipped:
            self.assertEqual(set(zipped.namelist()), {'ledger.json', 'manifest.json'})
            self.assertNotIn(active.encode(), zipped.read('ledger.json'))
        receipt = dict(self.store.operation_receipt(active))
        self.store.restore_backup({**backup, 'op_receipts': [{**receipt, 'key': expired}]})
        archive.restore(self.store, io.BytesIO(blob))
        self.assertEqual(dict(self.store.operation_receipt(active)), receipt)
        self.assertIsNone(self.store.operation_receipt(expired))
