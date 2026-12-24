"""元数据编辑不能进入汇率模块，也不能改动财务字段；复用固定样本库。"""
from contextlib import closing
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock
import tempfile
import unittest

from domain import ConflictError, ValidationError
from server.handlers import http_ledger
from tools.seed_samples import seed_listing_photos, open_store


from tests.record_fixture import complete, metadata_fill

class ForbiddenRates:
    def __getattr__(self, name):
        raise AssertionError('metadata save must not call rates.' + name)


class RecordMetadataTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.folder = Path(self.tmp.name)
        self.ids = seed_listing_photos(self.folder)
        self.store = open_store(self.folder)
        self.before = self.store.state()
        self.store.rates = ForbiddenRates()
        self.svc = SimpleNamespace(store=self.store, shops=None, artists=None, releases=None)
        self.h = SimpleNamespace(send=Mock())

    def tearDown(self):
        self.tmp.cleanup()

    def row(self, key):
        with closing(self.store.connect()) as db:
            return self.store.get(db, 'records', self.ids[key])

    def save(self, key='lift-fists', **patch):
        row = self.row(key)
        http_ledger.api_record_metadata(self.h, self.svc,
            {'id': row['id'], 'revision': row['revision'], **metadata_fill(row), **patch})
        return self.h.send.call_args.args[0]

    def test_metadata_and_photos_return_canonical_result_without_rates(self):
        old = self.row('lift-fists')
        result = self.save(note='照片与资料编辑', photos=[1, 0])
        saved = self.row('lift-fists')
        self.assertEqual(saved['revision'], old['revision'] + 1)
        self.assertEqual(saved['note'], '照片与资料编辑')
        self.assertEqual(saved['photoCount'], 2)
        self.assertEqual(saved['photoRevision'], old['photoRevision'] + 1)
        self.assertEqual(result['ids'], [saved['id']])
        self.assertEqual(result['records'][0]['photoRevision'], saved['photoRevision'])
        self.assertEqual(result['records'][0]['note'], '照片与资料编辑')
        self.assertEqual(result['audit'][-1]['action'], '修改专辑')
        for key in ('price', 'currency', 'date', 'fees', 'actual', 'location', 'status'):
            self.assertEqual(saved[key], old[key], key)
            self.assertNotIn(key, result['records'][0])
        self.assertNotIn('cost', result['records'][0])
        self.assertNotIn('rate', result['records'][0])
        self.assertNotIn('original', result['records'][0])

    def test_shared_note_returns_both_copies(self):
        result = self.save('dsotm-jp', noteAlbum='共享笔记已更新')
        self.assertEqual(len(result['records']), 2)
        self.assertTrue(all(r['noteAlbum'] == '共享笔记已更新' for r in result['records']))
        self.assertEqual({r['title'] for r in result['records']}, {'The Dark Side of the Moon'})

    def test_financial_fields_rejected_before_write(self):
        old = self.row('lift-fists')
        for key, value in [('price', '1'), ('fees', '0'), ('date', '2026-10-01'),
                           ('currency', 'CNY'), ('actual', '1'), ('location', 'new')]:
            with self.subTest(key=key), self.assertRaises(ValidationError):
                self.save(**{key: value})
        self.assertEqual(self.row('lift-fists'), old)

    def test_invalid_photos_and_stale_revision_do_not_write(self):
        old = self.row('lift-fists')
        with self.assertRaises(ValidationError):
            self.save(note='不能保存', photos=[99])
        self.assertEqual(self.row('lift-fists'), old)
        with self.assertRaises(ValidationError):
            http_ledger.api_record_metadata(self.h, self.svc,
                {'id': old['id'], 'revision': old['revision'] - 1, 'note': '旧表单'})
        self.assertEqual(self.row('lift-fists'), old)

    def test_metadata_mode_cannot_create_records_or_accept_batches(self):
        for body in ({'title': 'A', 'artist': 'B'}, {'items': []}):
            with self.subTest(body=body), self.assertRaises(ValidationError):
                self.store.save(body, metadata_only=True)

    def correct(self, row, **patch):
        http_ledger.api_record_correction(self.h, self.svc, {'id': row['id'], 'revision': row['revision'], **patch})
        return self.h.send.call_args.args[0]

    def test_copy_correction_preserves_all_other_fields_and_associations(self):
        old = self.row('dsotm-jp')
        # Simulate release data retained from an older version and a confirmed edition.
        old['releaseInfo'].update(musicBrainzReleaseId='11111111-2222-3333-4444-555555555555',
                                  tracklist=['曲目甲', '曲目乙'], legacyExtra={'kept': True})
        with closing(self.store.connect()) as db, db:
            self.store.put(db, 'records', old)
            settings = db.execute('SELECT key, data FROM meta ORDER BY key').fetchall()
        sibling = self.row('dsotm-en')
        result = self.correct(old, title='  更正标题 ', catalogNumber=' SAMPLE-01 ')
        after = self.row('dsotm-jp')
        self.assertEqual(after, {**old, 'title': '更正标题', 'revision': old['revision'] + 1,
                                 'releaseInfo': {**old['releaseInfo'], 'catalogNumber': 'SAMPLE-01'}})
        self.assertEqual(self.row('dsotm-en'), sibling)
        self.assertEqual({k: v for k, v in result.items() if k != 'audit'},
                         {'id': old['id'], 'revision': after['revision'], 'changed': True,
                          'title': '更正标题', 'catalogNumber': 'SAMPLE-01'})
        self.assertEqual([entry['action'] for entry in result['audit']], ['更正副本资料'])
        with closing(self.store.connect()) as db:
            self.assertEqual(db.execute('SELECT key, data FROM meta ORDER BY key').fetchall(), settings)

    def test_correction_noop_stale_and_invalid_fields_do_not_write(self):
        old = self.row('lift-fists')
        for patch in ({}, {'status': 'sold', 'title': '新名'}, {'releaseInfo': {}},
                      {'listed': True, 'catalogNumber': 'A'}, {'title': '  '},
                      {'title': 'A' * 501}, {'catalogNumber': None}, {'catalogNumber': 'A' * 5001},
                      {'revision': True, 'title': '新名'}):
            with self.subTest(patch=list(patch)), self.assertRaises(ValidationError):
                self.correct(old, **patch)
        noop = self.correct(old, title=' ' + old['title'] + ' ')
        self.assertEqual(noop, {'id': old['id'], 'revision': old['revision'], 'changed': False, 'audit': []})
        self.assertEqual(self.row('lift-fists'), old)
        with self.assertRaises(ConflictError):
            self.correct(old, revision=old['revision'] + 1, title=old['title'])
        self.assertEqual(self.row('lift-fists'), old)

    def test_title_only_preserves_missing_release_info_and_optional_number_can_be_cleared(self):
        old = self.row('ex-all-time')
        old.pop('releaseInfo', None)
        with closing(self.store.connect()) as db, db:
            self.store.put(db, 'records', old)
        self.correct(old, title='只改标题')
        after = self.row('ex-all-time')
        self.assertEqual(after, {**old, 'title': '只改标题', 'revision': old['revision'] + 1})
        self.assertFalse(self.correct(after, catalogNumber='')['changed'])
        old = self.row('dsotm-jp')
        self.correct(old, catalogNumber='')
        self.assertEqual(self.row('dsotm-jp'), {**old, 'revision': old['revision'] + 1,
                                                'releaseInfo': {**old['releaseInfo'], 'catalogNumber': ''}})
