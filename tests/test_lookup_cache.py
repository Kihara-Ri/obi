"""搜索过的资料存盘（server/lookup_cache.py）：新鲜期内不联网、过期重取、来源失败退回旧结果、半截结果不存、满了删最旧。
接口层：专辑文字搜索与艺人搜索在来源不可用时用上次的结果。不做真实请求。"""
import os
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from domain import ValidationError
from server.catalog import lookup_cache as lc
from server.handlers import http_catalog


class Clock:
    def __init__(self): self.t = 1_000_000.0
    def __call__(self): return self.t


def boom():
    raise ValidationError('资料库暂时不可用')


class LookupCacheTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory(); self.addCleanup(self.dir.cleanup)
        self.clock = Clock()
        self.cache = lc.LookupCache(self.dir.name, wall=self.clock)

    def test_fresh_hit_skips_fetch_and_stale_refetches(self):
        calls = []
        fetch = lambda: calls.append(1) or {'n': len(calls)}
        self.assertEqual(self.cache.get('k', 'metallica', fetch, 100), {'n': 1})
        self.assertEqual(self.cache.get('k', 'metallica', fetch, 100), {'n': 1})
        self.assertEqual(len(calls), 1)
        self.clock.t += 101
        self.assertEqual(self.cache.get('k', 'metallica', fetch, 100), {'n': 2})

    def test_source_down_falls_back_to_old_result_or_raises(self):
        self.cache.get('k', 'a', lambda: ['old'], 100)
        self.clock.t += 10_000
        self.assertEqual(self.cache.get('k', 'a', boom, 100), ['old'])
        with self.assertRaises(ValidationError): self.cache.get('k', 'never', boom, 100)

    def test_partial_results_are_not_kept(self):
        self.cache.get('k', 'a', lambda: [], 100, keep=bool)
        self.assertIsNone(self.cache.read('k', 'a'))
        with self.assertRaises(ValidationError): self.cache.get('k', 'a', boom, 100)

    def test_survives_restart_and_corrupt_files(self):
        self.cache.get('k', 'a', lambda: 1, 100)
        again = lc.LookupCache(self.dir.name, wall=self.clock)
        self.assertEqual(again.get('k', 'a', boom, 100), 1)
        again._path('k', 'a').write_text('{broken', encoding='utf-8')
        self.assertEqual(again.get('k', 'a', lambda: 2, 100), 2)

    def test_text_key_ignores_case_width_and_spaces(self):
        self.assertEqual(lc.text_key('  Rust   in ＰＥＡＣＥ '), 'rust in peace')

    def test_trims_oldest_when_full(self):
        with mock.patch.object(lc, 'MAX_FILES', 10):
            for i in range(11):
                self.cache.write('k', f'q{i}', i)
                p = self.cache._path('k', f'q{i}'); os.utime(p, (i, i))
            self.cache.write('k', 'last', 99)
            left = list((Path(self.dir.name) / 'k').glob('*.json'))
            self.assertLessEqual(len(left), 10)
            self.assertIsNone(self.cache.read('k', 'q0'))
            self.assertEqual(self.cache.read('k', 'last')['value'], 99)


class RouteFallbackTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory(); self.addCleanup(self.dir.cleanup)
        self.svc = SimpleNamespace(store=SimpleNamespace(path=str(Path(self.dir.name) / 'obi.sqlite3')),
                                   releases=object(), artists=object(), covers=None, lookup_cache=None)
        self.sent = []
        self.h = SimpleNamespace(send=self.sent.append)

    def test_album_search_uses_saved_result_when_sources_fail(self):
        album = {'id': 'x', 'title': 'Master of Puppets', 'artist': 'Metallica', 'cover': ''}
        with mock.patch('server.catalog.text_search.search_albums', return_value=([album], {'musicbrainz': 'found'})), \
             mock.patch('server.catalog.group_covers.attach_covers'):
            http_catalog.api_album_search(self.h, self.svc, {'text': 'Master of Puppets'})
        self.svc.lookup_cache._wall = lambda: 10 ** 12   # 过期很久
        with mock.patch('server.catalog.text_search.search_albums', side_effect=ValidationError('发行资料库暂时不可用')), \
             mock.patch('server.catalog.group_covers.attach_covers'):
            http_catalog.api_album_search(self.h, self.svc, {'text': 'master  of puppets'})
        self.assertEqual(self.sent[-1]['albums'], [album])

    def test_album_search_with_failed_source_is_not_saved(self):
        with mock.patch('server.catalog.text_search.search_albums', return_value=([], {'musicbrainz': '超时', 'discogs': 'none'})), \
             mock.patch('server.catalog.group_covers.attach_covers'):
            http_catalog.api_album_search(self.h, self.svc, {'text': 'boris'})
        self.assertIsNone(self.svc.lookup_cache.read('album-search', 'boris'))

    def test_artist_search_falls_back(self):
        found = {'text': 'Metallica', 'artists': [{'mbid': 'm', 'name': 'Metallica'}], 'exact': 'm'}
        with mock.patch('server.artists.artist_browse.search_artists', return_value=found):
            http_catalog.api_catalog_artists(self.h, self.svc, {'text': 'Metallica'})
        self.svc.lookup_cache._wall = lambda: 10 ** 12
        with mock.patch('server.artists.artist_browse.search_artists', side_effect=ValidationError('x')):
            http_catalog.api_catalog_artists(self.h, self.svc, {'text': 'metallica'})
        self.assertEqual(self.sent[-1], found)


if __name__ == '__main__':
    unittest.main()
