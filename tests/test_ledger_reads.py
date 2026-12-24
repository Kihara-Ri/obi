"""账本读取边界、摘要顺序及查询次数回归。"""
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from domain import NotFoundError
from server.agent_reads import find_copies
from server.mcp.mcp_summary import _saved
from tools.seed_samples import open_store, seed


class LedgerReads(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = Path(folder.name)
        self.ids = seed(root)
        self.store = open_store(root)
        self.svc = SimpleNamespace(store=self.store)

    def test_names_project_only_public_fields_and_batch_unique_keys(self):
        rid = self.ids['red']
        with self.store.reader() as db:
            record = self.store.get(db, 'records', rid)
            queries = []
            db.set_trace_callback(queries.append)
            self.assertEqual(self.store.record_names(db, []), {})
            self.assertEqual(queries, [])
            names = self.store.record_names(db, [rid] * 1000 + ['missing'])
            self.assertEqual(len(queries), 1)
            self.assertEqual(names, {rid: {k: record[k] for k in ('title', 'artist')}})
            queries.clear()
            self.assertEqual(self.store.record_names(db, [str(i) for i in range(500)] + [rid]), names)
            self.assertEqual(len(queries), 2)

    def test_summary_keeps_positions_and_limits_reads(self):
        rid, other = self.ids['red'], self.ids['wywh']
        result = {'ids': [rid, 'missing', rid, other, other]}
        with patch.object(self.store, 'record_names', wraps=self.store.record_names) as names:
            self.assertEqual(_saved(self.svc, [], {}, {}, result), [])
            names.assert_not_called()
            rows = _saved(self.svc, ['inventory:read'], {}, {}, result)
            names.assert_called_once()
            self.assertEqual(names.call_args.args[1], result['ids'][:4])
        self.assertTrue(rows[0]['title'])
        self.assertNotEqual(rows[0], rows[3])
        self.assertEqual(rows, [rows[0], {}, rows[0], rows[3], {}])

    def test_lookup_by_id_skips_full_scan(self):
        rid = self.ids['red']
        with patch.object(self.store, 'rows', side_effect=AssertionError('full scan')):
            result = find_copies(self.svc, {'id': f' {rid} '})
            self.assertEqual(result['copies'][0]['id'], rid)
            with self.assertRaisesRegex(NotFoundError, '找不到该副本'):
                find_copies(self.svc, {'id': 'missing'})
