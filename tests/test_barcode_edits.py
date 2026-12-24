"""Editable barcodes require MusicBrainz identity verification before a ledger write."""
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch

from domain import ValidationError
from server.handlers.http_catalog import api_barcode_lookup, api_verify_barcode
from server.handlers.http_ledger import api_record_metadata, api_records
from server.inventory.record_release import verify_barcode_release
from storage import Store
from tests.record_fixture import complete

EDITION = '11111111-1111-4111-8111-111111111111'
BARCODE = '4988013047105'
OTHER = '4006381333931'


class VerificationTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.store = Store(Path(self.tmp.name) / 'albums.sqlite3')
        self.ident = self.store.save(complete({'title':'Test Album', 'artist':'Fixture',
            'releaseInfo':{'barcode':BARCODE,'musicBrainzReleaseId':EDITION, 'country': 'JP'}}))['ids'][0]
        self.source = SimpleNamespace(release_details=Mock(return_value={'barcode':BARCODE}))
        self.svc = SimpleNamespace(store=self.store, releases=self.source, shops=None)
        self.h = SimpleNamespace(send=Mock())

    def tearDown(self):
        self.tmp.cleanup()

    def edited(self, barcode, edition=EDITION):
        record = next(r for r in self.store.state()['records'] if r['id']==self.ident)
        return {'id':self.ident,'revision':record['revision'],
            'releaseInfo':{**record['releaseInfo'], 'barcode':barcode,
                           'musicBrainzReleaseId':edition}}

    def save(self, body):
        with patch('server.handlers.http_ledger.prewarm'):
            api_records(self.h, self.svc, body if body.get('id') else complete(body))

    def test_exact_matching_barcode_can_be_saved(self):
        self.save(self.edited(BARCODE))
        self.assertFalse(self.source.release_details.called)  # unchanged
        api_verify_barcode(self.h, self.svc,
            {'barcode':BARCODE,'releaseId':EDITION})
        self.assertEqual(self.h.send.call_args.args[0]['valid'],True)
        self.source.release_details.assert_called_once_with(EDITION)

    def test_purchase_edit_without_release_info_keeps_release_and_saves(self):
        record = next(r for r in self.store.state()['records'] if r['id']==self.ident)
        self.save({'id':self.ident,'revision':record['revision'],'price':'880','currency':'JPY'})
        after = next(r for r in self.store.state()['records'] if r['id']==self.ident)
        self.assertEqual(float(after['price']), 880)
        self.assertEqual(after['releaseInfo']['musicBrainzReleaseId'], EDITION)
        self.assertEqual(after['releaseInfo']['barcode'], BARCODE)

    def test_upc_a_registered_release_accepts_zero_padded_ean(self):
        self.source.release_details.return_value = {'barcode': '888837168618'}
        api_verify_barcode(self.h, self.svc, {'barcode': '0888837168618', 'releaseId': EDITION})
        self.assertTrue(self.h.send.call_args.args[0]['valid'])

    def test_changed_barcode_fails_if_musicbrainz_release_does_not_match(self):
        original=self.edited(BARCODE)
        with self.assertRaisesRegex(ValidationError, '不属于当前发行版本'):
            self.save(self.edited(OTHER))
        self.assertEqual(self.edited(BARCODE),original)

    def test_changed_barcode_without_confirmed_release_rejected(self):
        with self.assertRaisesRegex(ValidationError,'查询并选择'):
            self.save(self.edited(OTHER, ''))

    def new_record(self, **info):
        return {'title':'Red', 'artist':'King Crimson', 'releaseInfo':{'catalogNumber':'IECP-50008', **info}}

    def test_new_discogs_release_is_verified_against_discogs_barcode(self):
        self.source.release_details.return_value = {'barcode':'4582213912173'}
        self.save(self.new_record(barcode='4582213912173', discogsReleaseId='7714607'))
        self.source.release_details.assert_called_once_with('discogs-7714607')
        with self.assertRaisesRegex(ValidationError, 'Discogs 中该条码'):
            self.save(self.new_record(barcode=BARCODE, discogsReleaseId='7714607'))

    def test_new_deezer_release_is_verified_against_deezer_barcode(self):
        self.source.release_details.return_value = {'barcode':'4582213912173'}
        self.save(self.new_record(barcode='4582213912173', deezerId='7714607'))
        self.source.release_details.assert_called_once_with('deezer-7714607')
        with self.assertRaisesRegex(ValidationError, 'Deezer 中该条码'):
            self.save(self.new_record(barcode=BARCODE, deezerId='7714607'))

    def test_new_itunes_release_is_verified_by_barcode_search(self):
        self.source.itunes = SimpleNamespace(has_barcode=Mock(side_effect=lambda ident, code: code == '4988064291892'))
        self.save(self.new_record(barcode='4988064291892', itunesId='1458696389'))
        self.source.itunes.has_barcode.assert_called_once_with('itunes-1458696389', '4988064291892')
        with self.assertRaisesRegex(ValidationError, 'iTunes 中该条码'):
            self.save(self.new_record(barcode=BARCODE, itunesId='1458696389'))
        self.assertFalse(self.source.release_details.called)

    def test_itunes_verifies_padding_without_changing_observed_barcode(self):
        self.source.itunes = SimpleNamespace(has_barcode=Mock(side_effect=lambda ident, code: code == '888837168618'))
        self.save(self.new_record(barcode='0888837168618', itunesId='1458696389'))
        info = next(r for r in self.store.state()['records'] if r['title'] == 'Red')['releaseInfo']
        self.assertEqual(info['barcode'], '0888837168618')

    def test_ndl_release_cannot_vouch_for_a_barcode(self):
        with self.assertRaisesRegex(ValidationError, '不登记条码'):
            self.save(self.new_record(barcode=BARCODE, ndlBibId='000010099246'))
        self.save(self.new_record(ndlBibId='000010099246'))   # 没有条码：按编号保存，不做条码核对

    def test_explicitly_confirmed_ndl_barcode_reuses_all_distinct_local_editions(self):
        self.source.release_details.return_value = {'format': 'CD', 'ndlBibId': '000010099246'}
        for bib in ('000010099246', '000010099246', '000010099247'):
            self.save(self.new_record(barcode=BARCODE, ndlBibId=bib, barcodeConfirmedByUser='1',
                                      format='CD', tracklist=['1-1 Title'], matrix='copy only'))
        self.assertEqual(self.source.release_details.call_count, 2)
        api_barcode_lookup(self.h, self.svc, {'medium': 'auto', 'barcode': BARCODE})
        result = self.h.send.call_args.args[0]
        self.assertEqual(result['sources'], {'local': 'found'})
        self.assertCountEqual([c['id'] for c in result['candidates']], ['ndl-000010099246', 'ndl-000010099247'])
        for candidate in result['candidates']:
            self.assertEqual(candidate['releaseInfo']['tracklist'], ['1-1 Title'])
            self.assertNotIn('matrix', candidate['releaseInfo'])
        api_verify_barcode(self.h, self.svc, {'barcode': BARCODE, 'releaseId': 'ndl-000010099246'})
        self.assertEqual(self.h.send.call_args.args[0]['barcodeConfirmedByUser'], '1')
        self.assertEqual(self.source.release_details.call_count, 2)

    def test_user_confirmation_requires_a_valid_barcode_and_ndl_id(self):
        with self.assertRaisesRegex(ValidationError, '校验位'):
            self.save(self.new_record(barcode='4988013047106', ndlBibId='000010099246', barcodeConfirmedByUser='1'))
        with self.assertRaisesRegex(ValidationError, '须绑定国会图书馆'):
            self.save(self.new_record(barcode=BARCODE, musicBrainzReleaseId=EDITION, barcodeConfirmedByUser='1'))
        self.assertFalse(self.source.release_details.called)

    def test_manual_release_saves_without_catalog_verification(self):
        self.save(self.new_record(manualRelease='1'))
        self.save(self.new_record(barcode='4582213912173', manualRelease='1'))
        self.assertFalse(self.source.release_details.called)
        saved = [r for r in self.store.state()['records'] if r['title']=='Red']
        self.assertEqual(len(saved), 2)
        self.assertEqual(saved[0]['releaseInfo']['manualRelease'], '1')
        self.assertEqual(saved[0]['releaseInfo']['musicBrainzReleaseId'], '')

    def test_checksum_invalid_rejected_before_database_query(self):
        with self.assertRaisesRegex(ValidationError,'校验位'):
            self.save(self.edited(BARCODE[:-1]+'4'))
        self.source.release_details.assert_not_called()

    def test_network_validation_error_must_not_save(self):
        self.source.release_details.side_effect=ValidationError('MusicBrainz 暂不可用')
        with self.assertRaisesRegex(ValidationError,'暂不可用'):
            self.save(self.edited(OTHER))
        self.assertEqual(self.edited(BARCODE)['releaseInfo']['barcode'],BARCODE)

    def test_barcode_cannot_be_removed_for_a_release_with_barcode(self):
        with self.assertRaisesRegex(ValidationError,'不能直接清除'):
            self.save(self.edited(''))

    def test_barcode_can_change_when_exact_release_data_confirms(self):
        self.source.release_details.return_value={'barcode':OTHER}
        self.save(self.edited(OTHER))
        self.assertEqual(self.edited(OTHER)['releaseInfo']['barcode'],OTHER)

    def test_legacy_unchanged_record_does_not_require_network(self):
        self.save(self.edited(BARCODE))
        self.source.release_details.assert_not_called()

    def test_verified_discogs_accepts_any_registered_barcode_and_preserves_input(self):
        self.source.release_details.return_value = {'barcode': OTHER, 'barcodes': [OTHER, BARCODE]}
        self.save(self.new_record(barcode=BARCODE, discogsReleaseId='7714607'))
        saved = next(r for r in self.store.state()['records'] if r['title'] == 'Red')
        self.assertEqual(saved['releaseInfo']['barcode'], BARCODE)

    def test_pending_can_save_its_own_barcode_but_not_an_invalid_one(self):
        self.save(self.new_record(barcode=BARCODE, pendingRelease='1'))
        saved = next(r for r in self.store.state()['records'] if r['title'] == 'Red')
        self.assertEqual(saved['releaseInfo']['pendingRelease'], '1')
        self.assertEqual(saved['releaseInfo']['barcode'], BARCODE)
        with self.assertRaisesRegex(ValidationError, '校验位'):
            self.save(self.new_record(barcode=BARCODE[:-1] + '6', manualRelease='1'))
        self.source.release_details.assert_not_called()

    def test_digital_reference_keeps_tracks_but_carries_no_physical_release_facts(self):
        self.source.itunes = SimpleNamespace(has_barcode=Mock(return_value=True))
        # 数字参考按「待核对」：资料库地区不算这张实物的，地区要人工选（countryOverride）
        self.save(self.new_record(barcode=BARCODE, itunesId='1458696389', country='US', countryOverride='US',
                                  format='CD', label='Digital label', releaseDate='2004-02-10',
                                  discCount='2', tracklist=['1-1 Title']))
        info = next(r for r in self.store.state()['records'] if r['title'] == 'Red')['releaseInfo']
        self.assertEqual({k: info[k] for k in ('country', 'releaseDate', 'label', 'discCount', 'catalogNumber')},
                         dict.fromkeys(('country', 'releaseDate', 'label', 'discCount', 'catalogNumber'), ''))
        self.assertEqual((info['itunesId'], info['format'], info['tracklist']), ('1458696389', 'CD', ['1-1 Title']))

    def test_region_validation_and_manual_provenance_on_both_save_routes(self):
        self.source.release_details.return_value = {'barcode': BARCODE, 'country': 'US'}
        with self.assertRaisesRegex(ValidationError, '有效.*地区'):
            self.save(self.new_record(barcode=BARCODE, musicBrainzReleaseId=EDITION, country='JA'))
        with self.assertRaisesRegex(ValidationError, '有效.*地区'):
            self.save(self.new_record(pendingRelease='1', countryOverride='JA'))
        self.save(self.new_record(barcode=BARCODE, musicBrainzReleaseId=EDITION, country='US'))
        saved = next(r for r in self.store.state()['records'] if r['title'] == 'Red')
        with patch('server.handlers.http_ledger.prewarm'):
            api_record_metadata(self.h, self.svc, {'id': saved['id'], 'revision': saved['revision'],
                'releaseInfo': {**saved['releaseInfo'], 'countryOverride': 'jp'}})
        info = self.h.send.call_args.args[0]['records'][0]['releaseInfo']
        self.assertEqual((info['country'], info['countryOverride']), ('US', 'JP'))


if __name__ == '__main__':
    unittest.main()
