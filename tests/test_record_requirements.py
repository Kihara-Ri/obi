"""保存必填口径（server/record_requirements.py）：缺哪一项都存不进去，换入口也一样。"""
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch

from domain import ValidationError
from storage import Store
from server.inventory.record_requirements import copy_region, obi_settled, physical_medium
from server.handlers.http_ledger import api_record_metadata, api_records
from tests.record_fixture import complete

FULL = {
    'title': 'Sample', 'artist': 'Artist', 'version': '标准塑料盒', 'obi': '无侧标',
    'releaseInfo': {'manualRelease': '1', 'format': 'CD', 'countryOverride': 'JP'},
    'price': '1000', 'currency': 'JPY', 'date': '2026-12-01', 'location': '示例店',
}


class RecordRequirementTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.store = Store(Path(self.tmp.name) / 'albums.sqlite3')
        self.svc = SimpleNamespace(store=self.store, shops=None, artists=None)
        patcher = patch('server.handlers.http_ledger.prewarm')
        patcher.start()
        self.addCleanup(patcher.stop)

    def tearDown(self):
        self.tmp.cleanup()

    def post(self, body, *, metadata=False):
        h = SimpleNamespace(send=Mock())
        (api_record_metadata if metadata else api_records)(h, self.svc, body)
        return h.send.call_args[0][0]

    def missing(self, body, *, metadata=False):
        with self.assertRaises(ValidationError) as caught:
            self.post(body, metadata=metadata)
        return str(caught.exception)

    def with_info(self, **info):
        return {**FULL, 'releaseInfo': {**FULL['releaseInfo'], **info}}

    def test_complete_record_saves(self):
        self.post(dict(FULL))
        self.assertEqual(len(self.store.state()['records']), 1)

    def test_each_missing_item_is_named(self):
        cases = {
            '发行版': self.with_info(manualRelease=''),
            '介质': self.with_info(format=''),
            '专辑名': {**FULL, 'title': ' '},
            '艺人': {**FULL, 'artist': ''},
            '地区': self.with_info(countryOverride=''),
            '包装': {**FULL, 'version': ''},
            '侧标': {**FULL, 'obi': ''},
            '买入金额': {**FULL, 'price': ''},
            '买入日期': {**FULL, 'date': ''},
            '购买渠道': {**FULL, 'location': ' '},
        }
        for label, body in cases.items():
            with self.subTest(label):
                self.assertEqual(self.missing(body), '还差：' + label)
        self.assertEqual(self.store.state()['records'], [])

    def test_several_missing_items_listed_in_form_order(self):
        body = {**self.with_info(format='', countryOverride=''), 'price': '', 'obi': ''}
        self.assertEqual(self.missing(body), '还差：介质、地区、侧标、买入金额')

    def test_unknown_region_and_packaging_do_not_count(self):
        self.assertIn('地区', self.missing(self.with_info(countryOverride='XU')))
        self.assertIn('包装', self.missing({**FULL, 'version': '待核对'}))
        self.assertIn('包装', self.missing({**FULL, 'version': 'unknown'}))

    def test_obi_is_optional_only_for_known_non_japanese_regions(self):
        blank = {**self.with_info(countryOverride='XE'), 'obi': ''}
        self.post(blank)
        self.assertFalse(self.store.state()['records'][0].get('obi'))   # 不代写「无侧标」
        for region in ('JP', ''):
            self.assertIn('侧标', self.missing({**blank, 'releaseInfo': {**FULL['releaseInfo'], 'countryOverride': region}}))
        group = {'musicBrainzReleaseId': 'x', 'regionCandidates': 'JP / TW'}
        self.assertFalse(obi_settled({'releaseInfo': group}))
        self.assertTrue(obi_settled({'releaseInfo': {**group, 'regionCandidates': 'US / TW'}}))

    def test_digital_format_is_not_a_physical_medium(self):
        self.assertEqual(physical_medium({'format': 'Digital Media'}), '')
        self.assertEqual(physical_medium({'format': '', 'media': [{'format': ''}, {'format': '12" Vinyl'}]}), 'vinyl')
        self.assertEqual(physical_medium({'format': 'Cassette'}), 'other')

    def test_zero_price_counts_as_filled(self):
        self.post({**FULL, 'price': '0'})

    def test_pending_release_needs_its_own_region(self):
        body = self.with_info(manualRelease='', pendingRelease='1', countryOverride='')
        self.assertEqual(self.missing(body), '还差：地区')
        self.post(self.with_info(manualRelease='', pendingRelease='1', countryOverride='US'))
        # 待核对 / 数字参考：资料库给的地区不算这张实物的
        self.assertEqual(copy_region({'pendingRelease': '1', 'country': 'US'}), '')
        self.assertEqual(copy_region({'catalogKind': 'digital', 'country': 'US'}), '')
        self.assertEqual(copy_region({'musicBrainzReleaseId': 'x', 'country': 'US'}), 'US')

    def test_unofficial_counts_as_settled(self):
        self.post(self.with_info(manualRelease='', unofficial='1'))

    def test_region_candidates_count_as_known(self):
        # 同版多地区只能绑定资料库版本时出现（联网），这里直接测口径
        self.assertEqual(copy_region({'musicBrainzReleaseId': 'x', 'regionCandidates': 'JP / TW'}), 'JP/TW')
        self.assertEqual(copy_region({'musicBrainzReleaseId': 'x', 'regionCandidates': 'XU'}), '')

    def test_acquisition_off_skips_purchase_fields(self):
        flags = {'acquisition': False, 'trading': False, 'circulation': False, 'showcase': False}
        self.store.set_modules(flags)
        self.post({k: v for k, v in FULL.items() if k not in ('price', 'date', 'location', 'currency')})
        self.assertEqual(self.missing({**FULL, 'obi': ''}), '还差：侧标')

    def saved(self):
        self.post(dict(FULL))
        return self.store.state()['records'][0]

    def test_metadata_edit_requires_complete_metadata(self):
        row = self.saved()
        base = {'id': row['id'], 'revision': row['revision']}
        self.assertEqual(self.missing({**base, 'obi': ''}, metadata=True), '还差：侧标')
        self.assertEqual(self.missing({**base, 'releaseInfo': {**FULL['releaseInfo'], 'countryOverride': 'XU'}},
                                      metadata=True), '还差：地区')
        self.post({**base, 'obi': '带侧标'}, metadata=True)
        self.assertEqual(self.store.state()['records'][0]['obi'], '带侧标')

    def test_old_incomplete_record_must_be_completed_when_edited(self):
        row = self.saved()
        # 模拟改规则前存下的旧记录：没有侧标
        with self.store.connect() as db:
            db.execute("UPDATE records SET data=json_set(data,'$.obi','') WHERE id=?", (row['id'],))
        row = self.store.state()['records'][0]
        self.assertEqual(self.missing({'id': row['id'], 'revision': row['revision'], 'title': 'New'},
                                      metadata=True), '还差：侧标')

    def test_purchase_edit_requires_price_date_location(self):
        row = self.saved()
        base = {'id': row['id'], 'revision': row['revision']}
        self.assertEqual(self.missing({**base, 'price': ''}), '还差：买入金额')
        self.assertEqual(self.missing({**base, 'date': '', 'location': ''}), '还差：买入日期、购买渠道')
        self.post({**base, 'price': '1200'})

    def test_partial_writes_without_purchase_fields_are_not_checked(self):
        row = self.saved()
        with self.store.connect() as db:
            db.execute("UPDATE records SET data=json_set(data,'$.location','') WHERE id=?", (row['id'],))
        row = self.store.state()['records'][0]
        self.post({'items': [{'id': row['id'], 'revision': row['revision'], 'askPrice': '3000'}]})

    def test_fixture_completes_without_overwriting(self):
        done = complete({'title': 'T', 'artist': 'A', 'obi': '带侧标', 'releaseInfo': {'countryOverride': 'US'}})
        self.assertEqual(done['obi'], '带侧标')
        self.assertEqual(done['releaseInfo']['countryOverride'], 'US')
        self.post(done)


if __name__ == '__main__':
    unittest.main()
