"""保存专辑时发行版核对要联网：只有落库那一步持有写锁，核对期间其他写请求不被堵住。"""
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock

from server import routes, write_control
from server.handlers import http_ledger
from storage import Store


from tests.record_fixture import complete, metadata_fill

class RecordWriteLockTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.store = Store(Path(self.tmp.name) / 'db.sqlite3')

    def tearDown(self): self.tmp.cleanup()

    def test_catalog_check_runs_outside_the_lock_and_save_inside(self):
        seen = []
        barcode = '4988013047105'
        def details(edition):
            seen.append(('verify', write_control.WRITE_LOCK.locked()))
            return {'barcode': barcode}
        save = self.store.save
        def locked_save(body, **kw):
            seen.append(('save', write_control.WRITE_LOCK.locked()))
            return save(body, **kw)
        self.store.save = locked_save
        svc = SimpleNamespace(store=self.store, shops=None, artists=None, releases=SimpleNamespace(release_details=details))
        http_ledger.api_records(SimpleNamespace(send=Mock()), svc, complete({
            'title': 'T', 'artist': 'A',
            'releaseInfo': {'barcode': barcode, 'musicBrainzReleaseId': '00000000-0000-0000-0000-000000000000'}}))
        self.assertEqual(seen, [('verify', False), ('save', True)])
        self.assertEqual(routes.POST['/api/records'][2], False)
        self.assertEqual(routes.POST['/api/records/metadata'][2], False)


if __name__ == '__main__':
    unittest.main()
