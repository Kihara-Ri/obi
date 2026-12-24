"""验证持久游标、HTTP 条件请求与客户端拼装。"""
import json
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
from types import SimpleNamespace
from unittest.mock import patch

from security import Auth
from server import Services
from server.sync.sync_feed import TABLES, TOMBSTONE_SECONDS
from storage import Store
from tests.auth_fixture import current_code, enroll_test_owner
from tests.sync_feed_fixture import DAY, PATH, SyncFeedTestCase, apply_changes


class SyncFeedTests(SyncFeedTestCase):
    def test_reset_and_incremental_client_match_state_after_edits_sales_shipment_and_restore(self):
        a, b, c = [self.buy(title) for title in ('A', 'B', 'C')]
        backup = self.store.backup()
        client, since = {}, None

        def sync():
            nonlocal client, since
            reply = self.pull(since)
            self.assertEqual(reply['reset'], since is None)
            client, since = apply_changes(client, reply), reply['cursor']
            state = json.loads(self.get('/api/state')[2])
            self.assertEqual(client, {table: state[table] for table in TABLES})
            for key in ('settings', 'modules', 'audit', 'rateService', 'service'):
                self.assertEqual(reply[key], state[key])
            return reply

        self.assertEqual(sync()['drop'], {table: [] for table in TABLES})
        self.store.save({'id': b, 'revision': 1, 'note': '新备注'})
        edited = sync()
        self.assertEqual([row['id'] for row in edited['put']['records']], [b])
        self.assertEqual(edited['order']['records'], [a, b, c])
        self.store.bulk({'action': 'delete', 'ids': [a]})
        trashed = sync()
        self.assertEqual(trashed['put']['records'][0]['status'], 'trash')
        self.assertEqual(trashed['drop']['records'], [])
        d = self.buy('D')
        added = sync()
        self.assertEqual([row['id'] for row in added['put']['records']], [d])
        self.assertNotIn('order', added)
        sale = self.store.sell({'ids': [b], 'gross': '160', 'date': DAY})['id']
        self.assertEqual(sync()['put']['sales'][0]['id'], sale)
        shipment = self.store.ship({'ids': [c], 'method': 'EMS', 'cost': '30', 'date': DAY})['id']
        self.assertEqual(sync()['put']['shipments'][0]['id'], shipment)
        self.store.restore_backup(backup)
        self.assertEqual(sync()['drop'], {'records': [d], 'sales': [sale], 'shipments': [shipment]})

    def test_rate_only_update_rederives_record_cost_and_sale_profit_with_shared_cache(self):
        rid = self.buy('报价待补')
        self.store.sell({'ids': [rid], 'gross': '160', 'date': DAY})
        fingerprint = self.store.fingerprint()
        with patch.object(self.store, 'state', wraps=self.store.state) as state:
            self.get('/api/state')
            first = self.pull()
            self.assertEqual(state.call_count, 1)
            self.assertIsNone(first['put']['records'][0]['cost'])
            self.assertIsNone(first['put']['sales'][0]['items'][0]['profit'])
            self.rates.table[DAY] = '4.8'
            delta = self.pull(first['cursor'])
            self.assertEqual(self.store.fingerprint(), fingerprint)
            self.assertEqual(delta['put']['records'][0]['cost'], '96.00')
            self.assertEqual(delta['put']['sales'][0]['items'][0]['profit'], '64.00')
            state_body = json.loads(self.get('/api/state')[2])
            for table in ('records', 'sales'):
                self.assertEqual(delta['put'][table], state_body[table])
            self.assertEqual(state.call_count, 2)

    def test_pure_reorder_survives_restart_and_later_revision(self):
        a, b, c = [self.buy(title) for title in ('A', 'B', 'C')]
        first = self.pull()
        with closing(self.store.connect()) as db, db:
            db.execute('UPDATE records SET rowid=-1 WHERE id=?', (b,))
        moved = self.pull(first['cursor'])
        self.assertEqual(moved['version'], first['version'] + 1)
        self.assertEqual(moved['put']['records'], [])
        self.assertEqual(moved['order']['records'], [b, a, c])
        self.svc = Services(store=Store(self.store.path, self.rates))
        d = self.buy('D')
        delta = self.pull(first['cursor'])
        self.assertFalse(delta['reset'])
        self.assertEqual(delta['version'], moved['version'] + 1)
        self.assertEqual([row['id'] for row in delta['put']['records']], [d])
        self.assertEqual(delta['order']['records'], [b, a, c, d])
        self.assertNotIn('order', self.pull(moved['cursor']))

    def test_expiration_floor_and_invalid_cursors(self):
        empty = self.store.backup()
        rid = self.buy('随后消失')
        first = self.pull()
        self.store.restore_backup(empty)
        with patch('server.sync.sync_feed.time', return_value=1_000_000) as clock:
            removed = self.pull(first['cursor'])
            self.assertEqual(removed['drop']['records'], [rid])
            clock.return_value += TOMBSTONE_SECONDS
            self.assertEqual(self.pull(first['cursor'])['drop']['records'], [rid])
            clock.return_value += 1
            expired = self.pull(first['cursor'])
            self.assertTrue(expired['reset'])
            self.assertEqual(expired['version'], removed['version'])
            self.assertFalse(self.pull(removed['cursor'])['reset'])
            for since in ('other:0', 'bad', f"{first['epoch']}:9999999999999999999", f"{first['epoch']}:-1"):
                with self.subTest(since=since):
                    self.assertTrue(self.pull(since)['reset'])
        self.svc.sync_feed.path.unlink()
        rebuilt = self.pull(removed['cursor'])
        self.assertTrue(rebuilt['reset'])
        self.assertNotEqual(rebuilt['epoch'], first['epoch'])

    def test_concurrent_requests_advance_once(self):
        since = self.pull()['cursor']
        self.buy('并发同步')
        with ThreadPoolExecutor(max_workers=4) as pool:
            replies = list(pool.map(self.pull, [since] * 8))
        self.assertEqual(replies[0]['version'], 1)
        self.assertTrue(all(reply == replies[0] for reply in replies))

    def test_auth_health_and_conditional_response(self):
        auth = self.svc.auth = Auth(self.root / 'auth.sqlite3')
        self.assertEqual(self.get(PATH)[0], 401)
        self.assertFalse(self.svc.sync_feed.path.exists())
        health = json.loads(self.get('/api/health')[2])
        self.assertEqual((type(health['apiLevel']), health['apiLevel']), (int, 1))
        enroll_test_owner(auth)
        cookie = 'album_session=' + auth.login(current_code())
        since = self.pull(Cookie=cookie)['cursor']
        path = f'{PATH}?since={since}'
        _, headers, raw = self.get(path, Cookie=cookie)
        conditional = {'Cookie': cookie, 'If-None-Match': headers['ETag']}
        status, unchanged, body = self.get(path, **conditional)
        self.assertEqual((status, unchanged['ETag'], body), (304, headers['ETag'], b''))
        self.svc.backups = SimpleNamespace(status=lambda: {'count': 1})
        status, changed, body = self.get(path, **conditional)
        self.assertEqual(status, 200)
        self.assertNotEqual(changed['ETag'], headers['ETag'])
        self.assertEqual(json.loads(body)['version'], json.loads(raw)['version'])
