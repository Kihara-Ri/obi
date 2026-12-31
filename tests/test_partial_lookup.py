"""单个资料库重试：只重查指定的库，其余沿用上次结果。"""
import unittest
from unittest.mock import patch

from domain import ValidationError
from server.catalog import catalog_queries


class Catalog:
    def __init__(self):
        self.calls = []
        self.failing = True

    def catalog(self, query, medium):
        self.calls.append('musicbrainz')
        return []

    def backups(self, barcode, catno, medium):
        def discogs():
            self.calls.append('discogs')
            if self.failing:
                raise ValidationError('Discogs 暂时不可用')
            return []

        def itunes():
            self.calls.append('itunes')
            return []
        return [('discogs', discogs), ('itunes', itunes)]


class Service:
    pass


class PartialLookupTests(unittest.TestCase):
    def lookup(self, svc, catalog, **extra):
        with patch.object(catalog_queries, 'releases', lambda _: catalog):
            return catalog_queries.lookup_sources(svc, '', 'X-1', lambda rows: rows, **extra)[1]

    def test_retries_only_the_failed_source(self):
        svc, catalog = Service(), Catalog()
        self.assertEqual(self.lookup(svc, catalog)['discogs'], 'Discogs 暂时不可用')
        catalog.calls, catalog.failing = [], False
        sources = self.lookup(svc, catalog, only='discogs')
        self.assertEqual(catalog.calls, ['discogs'])
        self.assertEqual(sources, {'musicbrainz': 'none', 'discogs': 'none', 'itunes': 'none'})

    def test_without_record_queries_everything(self):
        svc, catalog = Service(), Catalog()
        catalog.failing = False
        self.lookup(svc, catalog, only='discogs')
        self.assertEqual(sorted(catalog.calls), ['discogs', 'itunes', 'musicbrainz'])

    def test_rejects_unknown_source(self):
        with self.assertRaises(ValidationError):
            self.lookup(Service(), Catalog(), only='nowhere')
        with self.assertRaises(ValidationError):
            catalog_queries.retry_source({'source': 3})


if __name__ == '__main__':
    unittest.main()
