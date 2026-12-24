import unittest
from types import SimpleNamespace
from unittest.mock import Mock
from urllib.parse import parse_qs, urlsplit

from domain import clean_release_info, ValidationError
from twins import appearance, same_appearance
from server.catalog.release_catalog import ReleaseCatalog, display_release_title
from server.handlers.http_catalog import api_catalog_number_lookup


class ReleaseMetadataTests(unittest.TestCase):
    def test_non_barcode_release_can_be_confirmed_and_keep_packaging(self):
        data = clean_release_info({
            'barcode': '', 'musicBrainzReleaseId': '11111111-1111-4111-8111-111111111111',
            'catalogNumber': 'AMCY-2434', 'packaging': 'Cardboard/Paper Sleeve',
            'edition': 'vinyl replica paper sleeve edition', 'country': 'JP'})
        self.assertEqual(data['barcode'], '')
        self.assertEqual(data['packaging'], 'Cardboard/Paper Sleeve')
        self.assertEqual(data['country'], 'JP')

    def test_old_twin_snapshot_without_package_metadata_remains_current(self):
        record = {'title': 'A', 'artist': 'B', 'releaseInfo': {'barcode': '4988013047105',
                  'packaging': '', 'musicBrainzReleaseId': ''}}
        old = appearance(record)
        old['releaseInfo'].pop('packaging')
        self.assertTrue(same_appearance(record, old))
        record['releaseInfo']['packaging'] = 'Jewel Case'
        self.assertFalse(same_appearance(record, old))

    def test_editorial_brackets_only_at_title_boundary(self):
        self.assertEqual(display_release_title('[Led Zeppelin IV]'), 'Led Zeppelin IV')
        self.assertEqual(display_release_title('Foo [Live]'), 'Foo [Live]')

    def test_catalog_lookup_filters_partial_and_guesses(self):
        http = SimpleNamespace(send=Mock())
        candidate = lambda name: {'id': name, 'identifierMatch': True,
                                  'releaseInfo': {'catalogNumber': name}}
        svc = SimpleNamespace(releases=SimpleNamespace(catalog=Mock(return_value=[
            candidate('AMCY-2434'), candidate('AMCY-243'), candidate('OTHER-13')]),
            backups=lambda barcode, catno, medium='cd': []))
        api_catalog_number_lookup(http, svc, {'catalogNumber':'AMCY-2434'})
        result = http.send.call_args.args[0]
        self.assertEqual([c['id'] for c in result['candidates']], ['AMCY-2434'])
        svc.releases.catalog.assert_called_once_with({
            'title':'', 'artist':'', 'releaseInfo':{'barcode':'','catalogNumber':'AMCY-2434'}}, 'cd')
        with self.assertRaises(ValidationError):
            api_catalog_number_lookup(http, svc, {'catalogNumber':'*'})

    def test_catalog_lookup_queries_alternate_spellings_and_verifies_the_full_number(self):
        client = ReleaseCatalog()
        entries = [
            {'id': '1' * 36, 'media': [{'format': 'CD'}], 'label-info': [{'catalog-number': 'AMCY-2434'}]},
            {'id': '2' * 36, 'media': [{'format': 'CD'}], 'label-info': [{'catalog-number': 'AMCY-24341'}]},
        ]
        client._mb_json = Mock(return_value={'releases': entries})
        http = SimpleNamespace(send=Mock())
        api_catalog_number_lookup(http, SimpleNamespace(releases=client), {'catalogNumber': 'ａｍｃｙ — ２４３４'})
        query = parse_qs(urlsplit(client._mb_json.call_args.args[0]).query)['query'][0]
        self.assertEqual(query, r'catno:("AMCY\-2434" OR "AMCY2434" OR "AMCY 2434")')
        self.assertEqual([item['id'] for item in http.send.call_args.args[0]['candidates']], ['1' * 36])
