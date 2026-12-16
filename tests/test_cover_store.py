"""Shared artwork cache uses only the test directory and fixture transport."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch
from contextlib import closing

from domain import ValidationError
from server.cover_store import CoverStore, DAY, source, warm

IMAGE = (Path(__file__).resolve().parents[1] / 'static/icon-192.png').read_bytes()
GROUP = 'https://coverartarchive.org/release-group/00000000-0000-0000-0000-000000000001/front-250'
RELEASE = GROUP.replace('release-group', 'release')


class ArtworkTest(unittest.TestCase):
    def setUp(self):
        root = tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.read = Mock(return_value=IMAGE)
        self.cache = CoverStore(root.name, self.read)
        self.addCleanup(self.cache.pool.shutdown)
        self.root = root.name

    def test_concurrent_disk_and_content_dedup(self):
        with ThreadPoolExecutor(8) as pool:
            self.assertEqual(list(pool.map(self.cache.get, [GROUP] * 16)), [IMAGE] * 16)
        self.assertEqual(CoverStore(self.root, self.read).get(GROUP), IMAGE)
        self.read.assert_called_once()
        self.assertEqual(self.cache.get(RELEASE), IMAGE)
        self.assertEqual(self.read.call_count, 2)
        with closing(self.cache.connect()) as db:
            self.assertEqual(db.execute('select count(*) from images').fetchone()[0], 1)
            self.assertEqual(db.execute('select count(*) from refs').fetchone()[0], 2)

    def test_unavailable_does_not_destroy_stale_image(self):
        self.cache.get(GROUP)
        with closing(self.cache.connect()) as db, db:
            db.execute('update refs set saved=saved-?', (31 * DAY,))
        self.read.side_effect = ValidationError('offline')
        self.assertEqual(self.cache.get(GROUP), IMAGE)
        self.cache.pool.shutdown()
        self.assertEqual(self.read.call_count, 2)
        self.assertEqual(CoverStore(self.root, self.read).get(GROUP, refresh=True), IMAGE)

    def test_negative_cache_and_invalid_data(self):
        self.read.return_value = b'{}'
        self.assertIsNone(self.cache.get(GROUP))
        self.assertIsNone(self.cache.get(GROUP))
        self.read.assert_called_once()
        self.read.return_value = b'<html>'
        with self.assertRaises(ValidationError): self.cache.get(RELEASE)
        with self.assertRaises(ValidationError): self.cache.get(RELEASE)
        self.assertEqual(self.read.call_count, 2)

    def test_prefetch_only_approved_images(self):
        svc = Mock(cover_store=self.cache)
        with patch.object(self.cache, 'enqueue') as queue:
            warm(svc, [{'source':'musicbrainz', 'albumId':GROUP.split('/')[-2]},
                       {'cover':'https://archive.org/other'}, {'cover':'/api/photo/1/0'}, {}])
            queue.assert_called_once_with(GROUP)
        for url in ('https://archive.org/download/other', 'https://evil.test/album.png',
                    GROUP.replace('https:', 'http:'), GROUP.replace('org/', 'org.evil.test/'),
                    'https://is1-ssl.mzstatic.com/image/../file', GROUP.replace('https://','https://user@')):
            with self.assertRaises((ValueError, ValidationError)): source(url)
