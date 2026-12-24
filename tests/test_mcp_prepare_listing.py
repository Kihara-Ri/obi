"""准备发布：一次给齐资料，记住定价与默认值，不改副本也不碰闲鱼。"""
from contextlib import closing

from mcp_fixture import McpCase
from server.auth.oauth_device import LIBRARY


class PrepareListing(McpCase):
    def setUp(self):
        super().setUp()
        self.enable_reviews()
        self.store = self.server.RequestHandlerClass.services.store
        self.t = self.token('library', *LIBRARY.split())
        self.rid, self.other = self.ids['lift-fists'], self.ids['red']
        self.complete(self.rid, self.other)

    def ask(self, rid=None, **args):
        reply, data = self.call(self.t, 'prepare_listing', dict(id=rid or self.rid, **args))
        self.assertFalse(reply['isError'], data)
        self.summary = reply['_meta']['obi/summary']
        return data

    def gaps(self, data):
        return [m['code'] for m in data['missing']]

    def record(self, rid):
        with closing(self.store.connect()) as db:
            return self.store.get(db, 'records', rid)

    def write_copy(self):
        package = self.call(self.t, 'get_listing_package', dict(id=self.rid, photos=False))[1]
        plan = self.call(self.t, 'save_listing_copy',
                         dict(input=dict(id=self.rid, revision=package['revision'], title='标题', body='正文')))[1]['plan']
        self.approve(plan)
        self.call(self.t, 'save_listing_copy', dict(plan=plan))

    def list_it(self, rid, item, mode):
        self.call(self.t, 'record_listing_receipt', dict(
            id=rid, revision=self.record(rid)['revision'], itemId=item, status='online', price='81',
            shipping=mode, verifiedAt='2026-12-01T00:00:00Z'))

    def test_gaps_then_ready(self):
        before = self.record(self.rid)
        data = self.ask()
        self.assertEqual(self.gaps(data), ['salesCopy', 'price', 'shipping', 'location'])
        self.assertFalse(data['ready'])
        self.assertEqual(self.record(self.rid), before)
        self.write_copy()
        saved = self.record(self.rid)
        data = self.ask(price='255', shipping={'mode': 'free'}, location=' 样本市 ', saveDefaults=True)
        self.assertEqual((data['ready'], data['missing'], data['description']), (True, [], '标题\n\n正文'))
        self.assertEqual(data['price'], dict(value='255.00', source='copy'))
        self.assertEqual(data['location'], dict(value='样本市', source='default'))
        self.assertEqual(len(data['photoOrder']), data['photoCount'])
        self.assertEqual(data['medium'], 'CD')
        self.assertEqual(self.record(self.rid), saved)   # 只存设置，副本版本不变
        self.assertEqual([f['value'] for f in self.summary['fields']][:3], ['255.00 元', '包邮', '样本市'])
        self.assertEqual(self.ask()['price']['value'], '255.00')   # 下次直接带出
        path = data['download']['url'].split('/api/')[1]
        self.assertEqual(self.http('GET', '/api/' + path)[0], 200)

    def test_defaults_and_exceptions(self):
        self.ask(shipping={'mode': 'free'}, location='样本市', saveDefaults=True)
        self.ask(shipping={'mode': 'fixed', 'amount': '12'})   # 只这一张例外
        self.assertEqual(self.ask()['shipping'], dict(value=dict(mode='fixed', amount='12.00'), source='copy'))
        other = self.ask(self.other)
        self.assertEqual(other['shipping'], dict(value=dict(mode='free'), source='default'))
        self.assertIsNone(other['price']['value'])   # 定价不外溢到别的副本

    def test_falls_back_to_last_listing(self):
        self.list_it(self.other, '100000000011', {'mode': 'actual'})
        self.assertEqual(self.ask()['shipping'], dict(value=dict(mode='actual'), source='lastListing'))
        self.assertIn('listed', self.gaps(self.ask(self.other)))

    def test_same_album_shows_its_listing(self):
        with closing(self.store.connect()) as db, db:
            mine, row = self.store.get(db, 'records', self.rid), self.store.get(db, 'records', self.other)
            self.store.put(db, 'records', dict(row, title=mine['title'] + ' (2011 Remaster)', artist=mine['artist']))
        self.list_it(self.other, '100000000011', {'mode': 'free'})
        found = [r for r in self.ask()['sameAlbum'] if r['id'] == self.other]
        self.assertEqual([(r['itemId'], r['price'], r['listed']) for r in found], [('100000000011', '81.00', True)])
        self.assertNotIn(self.rid, [r['id'] for r in self.ask()['sameAlbum']])

    def test_rejects_bad_input_and_scope(self):
        for bad in (dict(price='0'), dict(price='-1'), dict(shipping={'mode': 'fixed'}), dict(location=' '),
                    dict(saveDefaults=True), dict(price='9', saveDefaults=True), dict(note='x')):
            reply, data = self.call(self.t, 'prepare_listing', dict(id=self.rid, **bad))
            self.assertTrue(reply['isError'], bad)
            self.assertEqual(data['code'], 'invalid_argument')
        self.assertIsNone(self.ask()['price']['value'])
        reader = self.token('reader', 'listing:read')
        self.assertEqual(self.call(reader, 'prepare_listing', dict(id=self.rid))[1]['code'], 'insufficient_scope')
