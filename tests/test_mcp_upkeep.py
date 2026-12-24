"""副本资料与照片、客户委托维护、收藏整理：Agent 的结果与界面保存相同。"""
from contextlib import closing
from http.client import HTTPConnection
from unittest.mock import Mock, patch
from urllib.parse import urlsplit

from server.auth import agent_clients
from server.auth.client_scope_storage import SCOPES
from server.operations.review_summary import describe
from tools.seed_samples import seed_models
from test_mcp_full_access import FullAccessTests as Base

PNG = b'\x89PNG\r\n\x1a\n' + b'0' * 40
ARTIST, OTHER, WORK = (c * 8 + '-1111-4111-8111-' + c * 12 for c in '123')


class Upkeep(Base):
    # 只借用夹具，不重复跑父类的测试
    for _name in [n for n in dir(Base) if n.startswith('test_')]:
        locals()[_name] = None
    del _name

    def setUp(self):
        super().setUp()
        self.complete(self.rid)   # 与编辑表单一样，必填资料齐了才能保存

    def meta(self, key):
        with closing(self.store.connect()) as db:
            return self.store.meta_get(db, key)

    def post(self, url, data, kind='application/octet-stream'):
        parts = urlsplit(url)
        with closing(HTTPConnection('127.0.0.1', self.server.server_port, timeout=5)) as conn:
            conn.request('POST', parts.path + '?' + parts.query, data, {'Content-Type': kind})
            response = conn.getresponse()
            response.read()
            return response.status

    def details(self, **changes):
        return self.write('manage_copy_details', id=self.rid, revision=self.get(self.rid)['revision'], **changes)

    def photos(self):
        folder = self.store.photos_dir / self.rid
        return [] if not folder.exists() else [p.read_bytes() for p in sorted(folder.iterdir(), key=lambda p: int(p.stem))]

    def test_notes_and_storage(self):
        self.details(note='试听笔记', noteAlbum='专辑笔记', storage='A-1')
        row = self.ok('inspect_copies', id=self.rid)['items'][0]
        self.assertEqual((row['note'], row['noteAlbum'], row['storage']), ('试听笔记', '专辑笔记', 'A-1'))
        self.details(note='')
        saved = self.get(self.rid)
        self.assertEqual((saved['note'], saved['storage']), ('', 'A-1'))
        self.assertIn('变更', self.refused('manage_copy_details', input=dict(id=self.rid, revision=0, note='x')))

    def test_photos_upload_reorder_and_delete(self):
        before = self.photos()
        self.assertGreaterEqual(len(before), 2)
        upload = self.ok('start_photo_upload', count=1)['uploads'][0]
        self.assertEqual(self.post(upload['url'], b'not an image'), 400)
        self.assertEqual(self.post(upload['url'], PNG, 'text/plain'), 415)
        self.assertEqual(self.post(upload['url'], PNG), 200)
        self.assertEqual(self.photos(), before)   # 上传只进暂存区
        self.details(photos=[dict(upload=upload['upload']), dict(keep=1), dict(keep=0)])
        self.assertEqual(self.photos(), [PNG, before[1], before[0]])
        self.details(photos=[dict(keep=2)])
        self.assertEqual(self.photos(), [before[0]])
        revision = self.get(self.rid)['revision']
        for bad in ([dict(keep=7)], [dict(upload='0' * 32)], [dict(keep=0), dict(keep=0)], [dict(keep=0, upload='0' * 32)]):
            self.refused('manage_copy_details', input=dict(id=self.rid, revision=revision, photos=bad))
        self.details(photos=[])
        self.assertEqual(self.photos(), [])

    def test_upload_address_dies_with_its_connection(self):
        url = self.ok('start_photo_upload')['uploads'][0]['url']
        self.assertEqual(self.post(url.replace('?t=', '?t=x'), PNG), 403)
        agent_clients.revoke(self.root, 'full')
        self.assertEqual(self.post(url, PNG), 403)

    def orders(self):
        data = self.ok('customer_orders')
        return data['revision'], data['items']

    def customer(self, **args):
        return self.write('manage_customer', revision=self.orders()[0], **args)

    def test_customer_order_and_item_upkeep(self):
        self.customer(name='测试客户')
        pid = next(p['id'] for p in self.orders()[1] if p['name'] == '测试客户')
        self.customer(action='edit_person', personId=pid, note='周末联系')
        self.store.change_reservations(dict(action='new_order', customer={'id': pid}, order={}, expectedRevision=self.orders()[0],
                                            items=[dict(artist='甲', title='一'), dict(artist='乙', title='二')]))
        person = lambda: next(p for p in self.orders()[1] if p['id'] == pid)
        order = person()['orders'][0]
        first, second = order['items']
        self.customer(personId=pid, orderId=order['id'], itemId=first['id'], deposit='20')
        self.customer(action='edit_order', personId=pid, orderId=order['id'], due='2026-12-31', note='一起寄')
        self.customer(action='edit_order', personId=pid, orderId=order['id'], note='分开寄')
        self.customer(action='edit_item', personId=pid, itemId=first['id'], requirement='带侧标')
        saved = person()
        self.assertEqual((saved['name'], saved['note']), ('测试客户', '周末联系'))
        self.assertEqual((saved['orders'][0]['due'], saved['orders'][0]['note']), ('2026-12-31', '分开寄'))
        item = saved['orders'][0]['items'][0]
        self.assertEqual((item['title'], item['requirement'], float(item['deposit'])), ('一', '带侧标', 20))
        self.customer(action='delete_item', personId=pid, itemId=second['id'])
        self.assertEqual(len(person()['orders'][0]['items']), 1)
        self.customer(action='delete_order', personId=pid, orderId=order['id'])
        self.assertEqual(person()['orders'], [])
        self.customer(action='delete_person', personId=pid)
        self.assertNotIn(pid, [p['id'] for p in self.orders()[1]])
        self.assertIn('不存在', self.refused('manage_customer', input=dict(action='delete_person', personId=pid, revision=self.orders()[0])))

    def test_groups_favorites_and_modules(self):
        self.write('manage_collection', action='set_modules', modules=dict(showcase=True), startPage='gallery')
        self.write('manage_collection', action='set_favorite', recordId=self.rid, liked=True)
        other = self.ids['illinois']
        read = lambda: self.ok('get_collection_settings')
        self.write('manage_collection', action='create_group', revision=read()['showcase']['revision'], name='常听', recordIds=[self.rid, other])
        data = read()
        group = data['showcase']['groups'][-1]
        self.assertEqual((data['modules']['showcase'], data['startPage'], data['favorites']), (True, 'gallery', [self.rid]))
        self.write('manage_collection', action='update_group', revision=data['showcase']['revision'], groupId=group['id'], recordIds=[other])
        saved = read()['showcase']
        self.assertEqual((saved['groups'][-1]['name'], saved['groups'][-1]['recordIds']), ('常听', [other]))
        self.assertIn('变更', self.refused('manage_collection', input=dict(action='delete_group', revision=0, groupId=group['id'])))
        self.write('manage_collection', action='delete_group', revision=saved['revision'], groupId=group['id'])
        self.assertNotIn(group['id'], [g['id'] for g in read()['showcase']['groups']])
        before = read()['modules']
        self.refused('manage_collection', input=dict(action='set_modules', modules=dict(acquisition=False, circulation=True)))
        self.assertEqual(read()['modules'], before)

    def test_artist_and_work_links(self):
        artist = self.get(self.rid)['artist']

        def source(path, *_args, **_kw):
            if path == 'artist':
                return dict(artists=[dict(id=ARTIST, name=artist)], count=1)
            if path.startswith('artist/'):
                return dict(id=ARTIST, name='资料库名称')
            return {'artist-credit': [dict(artist=dict(id=ARTIST))]}
        identities = self.meta('artist-identities-v1') or {}
        with patch.object(self.svc.artists.mb, 'get', side_effect=source):
            found = self.ok('get_artist', artist=artist, view='candidates')['candidates']
            self.assertEqual([c['mbid'] for c in found], [ARTIST])
            self.assertEqual(self.meta('artist-identities-v1') or {}, identities)   # 只查不绑定
            self.write('manage_collection', action='bind_artist', artist=artist, artistMbid=ARTIST)
            self.write('manage_collection', action='link_work', recordId=self.rid, releaseGroupMbid=WORK)
        self.assertEqual(self.meta('artist-identities-v1')[artist]['artistMbid'], ARTIST)
        self.assertEqual(self.meta('record-work-links-v1')[self.rid]['releaseGroupMbid'], WORK)
        self.write('manage_collection', action='unlink_work', recordId=self.rid)
        self.assertNotIn(self.rid, self.meta('record-work-links-v1'))

    def test_shop_icon_needs_a_saved_shop(self):
        shops = Mock()
        with patch.object(self.svc, 'shops', shops):
            self.assertIn('渠道', self.refused('manage_collection', input=dict(action='retry_shop_icon', name='没有的店')))
            self.write('manage_collection', action='retry_shop_icon', name=self.get(self.rid)['location'])
        shops.schedule.assert_called_once()

    def test_twin_edits(self):
        self.rid = seed_models(self.root)['lift-fists']
        self.store.set_modules({**self.ok('get_collection_settings')['modules'], 'showcase': True}, None)
        twin = self.ok('list_twins', id=self.rid)['items'][0]
        self.assertIn('disc', twin['surfaces'])
        value = dict(source='manual', outer=dict(cx=.5, cy=.5, rx=.4, ry=.4, angle=0))
        with patch.object(self.svc, 'plugins', Mock()):
            self.write('manage_collection', action='set_disc_calibration', twinId=twin['twinId'], role='disc', calibration=value)
        saved = self.ok('list_twins', id=self.rid)['items'][0]['surfaces']['disc']
        self.assertEqual(saved['discCalibration']['outer']['rx'], .4)
        facade = Mock()
        facade.index.side_effect = self.svc.twins.index
        facade.update_accessories.return_value = dict(ok=True)
        with patch.object(self.svc, 'twins', facade):
            self.write('manage_collection', action='set_accessories', twinId=twin['twinId'], components=[dict(kind='obi', sourceId='photo:2')])
        facade.update_accessories.assert_called_once_with(dict(id=twin['twinId'], components=[dict(kind='obi', sourceId='photo:2')]))

    def test_partial_connection_waits_for_the_owner(self):
        some = self.token('some', 'library:write')
        plan = self.call(some, 'manage_collection', dict(
            input=dict(action='set_favorite', recordId=self.rid, liked=True)))[1]
        self.assertTrue(plan['approvalRequired'])
        self.assertTrue(self.call(some, 'manage_collection', dict(plan=plan['plan']))[0]['isError'])
        self.assertIn('library:write', SCOPES)

    def test_approval_shows_what_gets_removed(self):
        some = self.token('some', 'stock:write', 'ledger:read')
        count, revision = len(self.photos()), self.get(self.rid)['revision']
        args = dict(id=self.rid, revision=revision, note='', photos=[])
        plan = self.call(some, 'manage_copy_details', dict(input=args))[1]
        text = describe('manage_copy_details', dict(preview=plan['preview'], values=args))
        self.assertIn('备注  清空', text)
        self.assertIn(f'保存后 0 张，新增 0 张，删除 {count} 张', text)
        group = describe('manage_collection', dict(values={}, preview=dict(action='创建展示组', after=dict(名称='常听'), liked=False)))
        self.assertIn('名称  常听', group)
        self.assertIn('喜欢  否', group)
