"""验证复制 SQLite 文件恢复时，已发给客户端的游标如何处理。"""
import json
from shutil import copyfile

from server import Services
from server.sync.sync_feed import TABLES
from storage import Store
from tests.sync_feed_fixture import SyncFeedTestCase, apply_changes


class SyncFeedRestoreTests(SyncFeedTestCase):
    def restore_files(self, *files):
        for snapshot, live in files:
            copyfile(snapshot, live)
        self.store = Store(self.store.path, self.rates)
        self.svc = Services(store=self.store)

    def assert_client_matches_state(self, base, reply):
        state = json.loads(self.get('/api/state')[2])
        self.assertEqual(apply_changes(base, reply), {table: state[table] for table in TABLES})

    def test_restoring_only_ledger_produces_a_delta(self):
        rid = self.buy('保留的副本')
        first = self.pull()
        ledger_snapshot = self.root / 'old-ledger.sqlite3'
        copyfile(self.store.path, ledger_snapshot)
        self.store.save({'id': rid, 'revision': 1, 'note': '恢复时撤回的备注'})
        added = self.buy('恢复时消失的副本')
        latest = self.pull(first['cursor'])
        client = apply_changes(apply_changes({}, first), latest)

        self.restore_files((ledger_snapshot, self.store.path))
        delta = self.pull(latest['cursor'])
        self.assertFalse(delta['reset'])
        self.assertEqual(delta['version'], latest['version'] + 1)
        self.assertEqual([row['id'] for row in delta['put']['records']], [rid])
        self.assertEqual(delta['drop']['records'], [added])
        self.assert_client_matches_state(client, delta)

    def test_restoring_both_files_rejects_a_cursor_from_the_replaced_history(self):
        rid = self.buy('恢复后不会再改的副本')
        first = self.pull()
        ledger_path, index_path = self.store.path, self.svc.sync_feed.path
        ledger_snapshot = self.root / 'old-ledger.sqlite3'
        index_snapshot = self.root / 'old-index.sqlite3'
        copyfile(ledger_path, ledger_snapshot)
        copyfile(index_path, index_snapshot)
        self.store.save({'id': rid, 'revision': 1, 'note': '客户端已同步，恢复后不存在'})
        latest = self.pull(first['cursor'])
        client = apply_changes(apply_changes({}, first), latest)

        self.restore_files((ledger_snapshot, ledger_path), (index_snapshot, index_path))
        self.buy('恢复后第一次写入')
        resumed = self.pull(first['cursor'])
        self.assertFalse(resumed['reset'])
        self.assertEqual(resumed['version'], latest['version'])
        self.assertNotEqual(resumed['cursor'], latest['cursor'])
        self.buy('恢复后第二次写入')
        current = self.pull(resumed['cursor'])
        self.assertFalse(current['reset'])
        self.assertGreater(current['version'], latest['version'])
        self.assertEqual(current['epoch'], latest['epoch'])
        rejected = self.pull(latest['cursor'])
        self.assertTrue(rejected['reset'])
        self.assertEqual(rejected['cursor'], current['cursor'])
        self.assert_client_matches_state(client, rejected)

    def test_two_part_since_without_version_token_resets(self):
        first = self.pull()
        self.buy('两段游标要整份重拉')
        delta = self.pull(f"{first['epoch']}:{first['version']}")
        self.assertTrue(delta['reset'])
        self.assertFalse(self.pull(first['cursor'])['reset'])
