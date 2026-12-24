"""一批保存文案、精简后的预览与资料包。只用合成账本和本地 HTTP。"""
from contextlib import closing
import io
import json
from unittest.mock import patch
from urllib.parse import urlsplit
import zipfile

from mcp_fixture import McpCase
from server.auth.oauth_device import LIBRARY
from server.operations.preview_diff import edition

SAVE = 'save_listing_copy'


class CopyBatch(McpCase):
    def setUp(self):
        super().setUp()
        self.enable_reviews()
        self.rids = [self.ids[k] for k in ('lift-fists', 'red', 'dsotm-jp')]
        self.complete(*self.rids)
        self.store = self.server.RequestHandlerClass.services.store
        self.t = self.token('library', *LIBRARY.split())

    def package(self, rid):
        return self.call(self.t, 'get_listing_package', dict(id=rid, photos=False))[1]

    def drafts(self):
        return [dict(id=rid, revision=self.package(rid)['revision'], title=f'标题{i}', body=f'正文{i}')
                for i, rid in enumerate(self.rids)]

    def test_batch_saves_together(self):
        items = self.drafts()
        plan = self.call(self.t, SAVE, dict(input=dict(items=items)))[1]
        self.assertEqual(len(plan['preview']['targets']), 3)
        self.assertEqual(plan['preview']['replaces'], [None] * 3)
        self.assertNotIn('正文0', json.dumps(plan['preview'], ensure_ascii=False))
        page = json.loads(self.http('GET', '/api/clients/activity', headers=self.owner)[1])
        summary = page['pending'][0]['summary']                     # 本人审批时仍看到每份全文
        for row in items:
            self.assertIn('\n'.join([row['id'], '', row['title'], '', row['body']]), summary)
        self.approve(plan['plan'])
        reply, saved = self.call(self.t, SAVE, dict(plan=plan['plan']))
        self.assertEqual((saved['committed'], saved['verified'], saved['needsReview'], saved['total']), (True, True, False, 3))
        self.assertEqual([r['id'] for r in saved['items']], self.rids)
        self.assertIn('共 3 项', reply['_meta']['obi/receipt']['line'])
        self.assertEqual(self.call(self.t, SAVE, dict(plan=plan['plan']))[1], saved)
        for row, done in zip(items, saved['items']):
            current = self.package(row['id'])
            self.assertEqual(current['salesCopy'], dict(title=row['title'], body=row['body'], needsReview=False))
            self.assertEqual((current['revision'], done['revision']), (row['revision'] + 1,) * 2)
        again = self.call(self.t, SAVE, dict(input=dict(items=self.drafts())))[1]
        self.assertEqual(again['preview']['replaces'], ['标题0', '标题1', '标题2'])

    def test_one_stale_copy_stops_the_batch(self):
        items = self.drafts()
        plan = self.call(self.t, SAVE, dict(input=dict(items=items)))[1]['plan']
        self.approve(plan)
        with closing(self.store.connect()) as db, db:
            for rid in self.rids[1:]:
                row = self.store.get(db, 'records', rid)
                self.store.put(db, 'records', dict(row, revision=row['revision'] + 1))
        failed = self.call(self.t, SAVE, dict(plan=plan))[1]
        self.assertEqual(failed['code'], 'conflict')
        self.assertNotIn(self.rids[0], failed['message'])
        for rid in self.rids[1:]:
            self.assertIn(rid, failed['message'])
        self.assertNotIn('salesCopy', self.package(self.rids[0]))

    def test_invalid_batches(self):
        items = self.drafts()
        for bad in ({}, dict(items=[]), dict(items=items[:1] * 2), dict(items[0], items=items), dict(items=[dict(id=self.rids[0])]),
                    dict(items=items * 7), {k: v for k, v in items[0].items() if k != 'body'}):
            with self.subTest(bad=list(bad)):
                self.assertEqual(self.call(self.t, SAVE, dict(input=bad))[1]['code'], 'invalid_argument')
        other = self.token('other', 'listing:read', 'copy:write')
        self.call(other, 'get_listing_package', dict(id=self.rids[0], photos=False))
        reply, error = self.call(other, SAVE, dict(input=dict(items=items)))
        self.assertEqual(reply['_meta']['obi/receipt']['reason'], '缺少当前资料')
        self.assertNotIn(self.rids[0], error['message'])
        self.assertIn(self.rids[1], error['message'])

    def test_package_lists_tracks_once(self):
        rid = self.rids[0]
        with closing(self.store.connect()) as db, db:
            row = self.store.get(db, 'records', rid)
            row['releaseInfo'].update(tracklist=['1-1 甲', '1-2 乙'], media=[dict(position=1, format='CD', title='', tracks=[
                dict(position=1, title='甲'), dict(position=2, title='乙')])])
            self.store.put(db, 'records', row)
        package = self.call(self.t, 'get_listing_package', dict(id=rid))[1]
        self.assertNotIn('tracklist', package['facts']['release'])
        self.assertEqual(len(package['facts']['release']['media'][0]['tracks']), 2)
        self.assertNotIn('photos', package)
        url = urlsplit(package['download']['url'])
        with zipfile.ZipFile(io.BytesIO(self.http('GET', f'{url.path}?{url.query}')[1])) as archive:
            materials = json.loads(archive.read('materials.json'))
        self.assertEqual(len(materials['facts']['release']['tracklist']), 2)      # 下载的清单不变
        self.assertEqual(len(materials['photos']), len(package['photoOrder']))
        with closing(self.store.connect()) as db, db:
            row['releaseInfo'].pop('media')
            self.store.put(db, 'records', row)
        self.assertEqual(self.package(rid)['facts']['release']['tracklist'], ['1-1 甲', '1-2 乙'])

    def test_edition_preview_keeps_only_changes(self):
        rid = self.rids[0]
        changes = dict(matrix='A-01', condition='有划痕', evidence=dict(matrix='内圈', condition='盘面'))
        args = dict(id=rid, revision=self.package(rid)['revision'], changes=changes)
        plan = self.call(self.t, 'update_edition', dict(input=args))[1]
        self.assertEqual(plan['preview']['after'], dict(condition='有划痕', releaseInfo=dict(matrix='A-01')))
        self.assertNotIn('evidence', plan['preview'])
        page = json.loads(self.http('GET', '/api/clients/activity', headers=self.owner)[1])
        self.assertIn('Jewel Case', page['pending'][0]['summary'])  # 审批内容仍完整

    def test_edition_diff_shows_clearing_and_identity(self):
        full = dict(targets=[], coverChanged=False, before=dict(releaseInfo=dict(edition='首版', label='甲', tracklist=['a'])),
                    after=dict(releaseInfo=dict(edition='', label='甲', tracklist=['a', 'b'])))
        slim = edition(full, {})
        self.assertEqual(slim['before']['releaseInfo'], dict(edition='首版', trackCount=1))
        self.assertEqual(slim['after']['releaseInfo'], dict(edition='', trackCount=2))
        self.assertEqual(edition(full, dict(candidate='x'))['after']['releaseInfo']['label'], '甲')

    def test_unreadable_after_commit_is_not_a_failure(self):
        plan = self.call(self.t, SAVE, dict(input=dict(items=self.drafts())))[1]['plan']
        self.approve(plan)
        with patch('server.inventory.copy_writes.receipt', side_effect=OSError):
            saved = self.call(self.t, SAVE, dict(plan=plan))[1]
        self.assertEqual((saved['committed'], saved['verified']), (True, False))
