"""找专辑「按艺人找」：艺人候选与完全一致判定、作品分页、页缓存与封面白名单、来源失败。

复用 test_artists 的假 opener / 时钟环境；不读取真实 data/，不做真实请求。
"""
import unittest

from domain import ValidationError
from server.artists.artist_browse import search_artists, browse_works
from server.artists import SourceUnavailableError
from tests.test_artists import (Harness, MBID_A, MBID_B, RG_1, RG_2, SEARCH_ARTIST, BROWSE_RG,
                                artist_entry, rg_entry, raise_os_error)


class ArtistBrowseTests(unittest.TestCase):
    def make(self, routes):
        h = Harness(routes).start()
        self.addCleanup(h.close)
        return h

    def test_exact_name_ignores_case_and_leading_the(self):
        h = self.make([(lambda u: SEARCH_ARTIST in u, lambda u: {'count': 2, 'artists': [
            artist_entry(MBID_B, 'Smashing Pumpkins Tribute', score=100),
            artist_entry(MBID_A, 'The Smashing Pumpkins', score=98, type='Group', area={'name': 'United States'})]})])
        r = search_artists(h.service, '  smashing pumpkins ')
        self.assertEqual(r['exact'], MBID_A)
        self.assertEqual([a['mbid'] for a in r['artists']], [MBID_B, MBID_A])
        self.assertEqual(r['artists'][1]['area'], 'United States')
        self.assertEqual(search_artists(h.service, 'THE SMASHING PUMPKINS')['exact'], MBID_A)

    def test_alias_counts_and_partial_does_not(self):
        h = self.make([(lambda u: SEARCH_ARTIST in u, lambda u: {'count': 1, 'artists': [
            artist_entry(MBID_A, '椎名林檎', aliases=[{'name': 'Ringo Sheena'}])]})])
        self.assertEqual(search_artists(h.service, 'ringo sheena')['exact'], MBID_A)
        self.assertIsNone(search_artists(h.service, 'Ringo')['exact'])

    def test_bad_query_and_source_down(self):
        h = self.make([(lambda u: SEARCH_ARTIST in u, raise_os_error)])
        with self.assertRaises(ValidationError): search_artists(h.service, '  ')
        with self.assertRaises(ValidationError): search_artists(h.service, 'x' * 121)
        with self.assertRaises(SourceUnavailableError): search_artists(h.service, 'Boris')

    def test_short_rate_limit_waits_and_retries_once(self):
        state = {'n': 0}
        def respond(u):
            state['n'] += 1
            if state['n'] == 1: return (503, {'Retry-After': '2'}, b'')
            return {'count': 1, 'artists': [artist_entry(MBID_A, 'Boris')]}
        h = self.make([(lambda u: SEARCH_ARTIST in u, respond)])
        self.assertEqual(search_artists(h.service, 'boris')['exact'], MBID_A)
        self.assertEqual(state['n'], 2)

    def test_repeated_global_busy_keeps_waiting_within_budget(self):
        # MusicBrainz 全站繁忙时连续回 503 retry-after: 1：累计不超过 8 秒就一直等，超过才报不可用
        state = {'n': 0}
        def respond(u):
            state['n'] += 1
            if state['n'] <= 3: return (503, {'Retry-After': '1'}, b'')
            return {'count': 1, 'artists': [artist_entry(MBID_A, 'Boris')]}
        h = self.make([(lambda u: SEARCH_ARTIST in u, respond)])
        self.assertEqual(search_artists(h.service, 'boris')['exact'], MBID_A)
        self.assertEqual(state['n'], 4)
        h2 = self.make([(lambda u: SEARCH_ARTIST in u, lambda u: (503, {'Retry-After': '30'}, b''))])
        with self.assertRaises(SourceUnavailableError): search_artists(h2.service, 'boris')

    def test_works_page_cached_and_known_for_artwork(self):
        h = self.make([(lambda u: BROWSE_RG in u, lambda u: {'release-group-count': 2, 'release-groups': [
            rg_entry(RG_1, 'Siamese Dream', '1993-07-27'), rg_entry(RG_2, 'Cherub Rock', '1993', primary='Single')]})])
        r = browse_works(h.service, MBID_A, 0)
        self.assertEqual(r['total'], 2)
        self.assertIsNone(r['nextOffset'])
        self.assertEqual([w['category'] for w in r['works']], ['album', 'single'])
        self.assertTrue(h.service._rg_known(RG_1))
        calls = len(h.opener.calls)
        self.assertEqual(browse_works(h.service, MBID_A, 0)['works'], r['works'])
        self.assertEqual(len(h.opener.calls), calls)   # 页缓存命中，不再请求

    def test_next_offset_and_validation(self):
        h = self.make([(lambda u: BROWSE_RG in u, lambda u: {'release-group-count': 150, 'release-groups': [
            rg_entry(RG_1, 'A')]})])
        self.assertEqual(browse_works(h.service, MBID_A, '0')['nextOffset'], 1)
        with self.assertRaises(ValidationError): browse_works(h.service, 'nope', 0)
        with self.assertRaises(ValidationError): browse_works(h.service, MBID_A, -1)
        with self.assertRaises(ValidationError): browse_works(h.service, MBID_A, 'x')

    def test_stale_cache_survives_source_failure(self):
        state = {'down': False}
        def respond(u):
            if state['down']: raise OSError('down')
            return {'release-group-count': 1, 'release-groups': [rg_entry(RG_1, 'A')]}
        h = self.make([(lambda u: BROWSE_RG in u, respond)])
        browse_works(h.service, MBID_A, 0)
        state['down'] = True
        h.clock.now += 8 * 86400
        self.assertEqual(len(browse_works(h.service, MBID_A, 0)['works']), 1)
        with self.assertRaises(SourceUnavailableError): browse_works(h.service, MBID_B, 0)


if __name__ == '__main__':
    unittest.main()
