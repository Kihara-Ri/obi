"""Discogs 备用来源：精确标识匹配、CD 过滤、详情映射、限流冷却；响应均为固定夹具，不连网。"""
import json
import unittest
from io import BytesIO
from urllib.error import HTTPError

from domain import ValidationError
from server.catalog.discogs_catalog import DiscogsCatalog

SEARCH = {'results': [
    {'id': 7714607, 'type': 'release', 'title': 'King Crimson - Red', 'catno': 'IECP-50008', 'country': 'Japan',
     'year': '2008', 'format': ['CD', 'HDCD', 'Album', 'Limited Edition', 'Reissue'], 'format_quantity': 1,
     'barcode': ['4 582213 912173'], 'label': ['Discipline Global Mobile', 'Robert Fripp']},
    {'id': 2, 'type': 'release', 'title': 'King Crimson - Red', 'format': ['Vinyl'], 'barcode': ['4582213912173']},
    {'id': 3, 'type': 'release', 'title': 'Other - Thing', 'format': ['CD'], 'barcode': ['999'], 'catno': 'X-1'}]}
RELEASE = {'id': 7714607, 'country': 'Japan', 'released': '2008-03-26', 'formats': [{'name': 'CD', 'qty': '1', 'descriptions': ['HDCD', 'Reissue']}],
           'labels': [{'name': 'Discipline Global Mobile', 'catno': 'IECP-50008'}], 'identifiers': [{'type': 'Barcode', 'value': '4582213912173'}],
           'tracklist': [{'position': '1', 'title': 'Red', 'duration': '4:12', 'type_': 'track'},
                         {'position': '2', 'title': 'Fallen Angel', 'duration': '', 'type_': 'track'}]}


class FakeOpener:
    def __init__(self, *bodies): self.bodies, self.urls, self.requests = list(bodies), [], []
    def open(self, request, timeout=None):
        self.urls.append(request.full_url); self.requests.append(request)
        body = self.bodies.pop(0)
        if isinstance(body, int): raise HTTPError(request.full_url, body, 'x', {}, BytesIO())
        return BytesIO(json.dumps(body).encode())


def catalog(*bodies):
    opener = FakeOpener(*bodies)
    return DiscogsCatalog(opener=opener, sleep=lambda s: None, clock=lambda: 0.0), opener


class DiscogsCatalogTests(unittest.TestCase):
    def test_barcode_search_keeps_only_exact_cd_matches(self):
        service, opener = catalog(SEARCH)
        found = service.search(barcode='4582213912173')
        self.assertIn('barcode=4582213912173', opener.urls[0])
        self.assertEqual([c['id'] for c in found], ['discogs-7714607'])
        c = found[0]
        self.assertEqual((c['title'], c['artist'], c['source']), ('Red', 'King Crimson', 'discogs'))
        self.assertEqual((c['releaseInfo']['catalogNumber'], c['releaseInfo']['country'], c['releaseInfo']['discogsReleaseId']),
                         ('IECP-50008', 'JP', '7714607'))
        self.assertEqual(c['releaseInfo']['barcode'], '4582213912173')

    def test_catalog_number_search_ignores_punctuation_and_case(self):
        service, opener = catalog(SEARCH)
        self.assertEqual(len(service.search(catno='iecp50008')), 1)
        self.assertIn('catno=IECP-50008', opener.urls[0])

    def test_catalog_number_search_uses_fallback_after_no_exact_results(self):
        service, opener = catalog({'results': []}, SEARCH)
        self.assertEqual(len(service.search(catno='ｉｅｃｐ　５０００８')), 1)
        self.assertIn('catno=IECP50008', opener.urls[1])

    def test_release_details_map_tracks_and_identity(self):
        service, _ = catalog(RELEASE)
        info = service.release_details('discogs-7714607')
        self.assertEqual(info['barcode'], '4582213912173')
        self.assertEqual(info['tracklist'], ['1-1 Red', '1-2 Fallen Angel'])
        self.assertEqual(info['barcodes'], ['4582213912173'])
        self.assertEqual(info['media'][0]['tracks'][0]['lengthMs'], 252000)
        self.assertNotIn('lengthMs', info['media'][0]['tracks'][1])
        with self.assertRaises(ValidationError): service.release_details('discogs-abc')

    def test_release_details_packaging_only_from_known_terms(self):
        service, _ = catalog(RELEASE)
        self.assertEqual(service.release_details('discogs-7714607')['packaging'], '')
        for formats, expected in (([{'name': 'CD', 'descriptions': ['Album', 'Digipak']}], 'Digipak'),
                                  ([{'name': 'CD', 'text': 'Slimline Jewel Case'}], 'Slim Jewel Case'),
                                  ([{'name': 'CD', 'descriptions': ['Gatefold', 'Digibook']}], 'Digibook'),
                                  ([{'name': 'CD', 'text': 'Some odd tin'}], '')):
            service, _ = catalog(dict(RELEASE, formats=formats))
            self.assertEqual(service.release_details('discogs-7714607')['packaging'], expected)

    def test_vinyl_release_reports_size_and_sides_and_is_checked_by_medium(self):
        tracks = [{'position': 'A1', 'title': 'One'}, {'position': 'A2', 'title': 'Two'}, {'position': 'B1', 'title': 'Three'},
                  {'position': 'C1', 'title': 'Four'}]
        vinyl = dict(RELEASE, formats=[{'name': 'Vinyl', 'qty': '2', 'descriptions': ['LP', '12"']}], tracklist=tracks)
        info = catalog(vinyl)[0].release_details('discogs-7714607')
        self.assertEqual(info['format'], '12" Vinyl')
        self.assertEqual([[(t['position'], t.get('number')) for t in d['tracks']] for d in info['media']],
                         [[(1, 'A1'), (2, 'A2'), (3, 'B1')], [(1, 'C1')]])
        from server.catalog.release_catalog import ReleaseCatalog
        self.assertEqual(ReleaseCatalog(discogs=catalog(vinyl)[0]).release_details('discogs-7714607', 'vinyl')['format'], '12" Vinyl')
        with self.assertRaisesRegex(ValidationError, 'CD'):
            ReleaseCatalog(discogs=catalog(vinyl)[0]).release_details('discogs-7714607', 'cd')

    def test_rate_limit_enters_cooldown_without_more_requests(self):
        service, opener = catalog(429)
        with self.assertRaises(ValidationError): service.search(barcode='4582213912173')
        with self.assertRaises(ValidationError): service.search(barcode='4988013047105')
        self.assertEqual(len(opener.urls), 1)


if __name__ == '__main__':
    unittest.main()


class DiscogsTokenTests(unittest.TestCase):
    def test_search_needs_token_and_sends_it(self):
        self.assertFalse(DiscogsCatalog().searchable)
        opener = FakeOpener(SEARCH)
        service = DiscogsCatalog(opener=opener, sleep=lambda s: None, clock=lambda: 0.0, token=' abc ')
        self.assertTrue(service.searchable)
        service.search(barcode='4582213912173')
        self.assertEqual(opener.requests[0].get_header('Authorization'), 'Discogs token=abc')

    def test_backups_skip_discogs_without_token(self):
        from server.catalog.release_catalog import ReleaseCatalog
        releases = ReleaseCatalog(mb=None, discogs=DiscogsCatalog())
        self.assertEqual([name for name, _ in releases.backups(barcode='4988017070611')], [])
        self.assertEqual([name for name, _ in releases.backups(catno='BVCR-1')], [])
        releases.discogs = DiscogsCatalog(token='t')
        self.assertEqual([name for name, _ in releases.backups(barcode='4988017070611')], ['discogs'])

    def test_unauthorized_says_token(self):
        service = DiscogsCatalog(opener=FakeOpener(401), sleep=lambda s: None, clock=lambda: 0.0, token='bad')
        with self.assertRaisesRegex(ValidationError, '令牌'): service.search(barcode='1')
