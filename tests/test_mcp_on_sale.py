"""核对在售列表：只更新确定的价格，找出没登记和疑似重复的商品，不动上架标记。"""
from contextlib import closing
import unittest

from mcp_fixture import McpCase
from server.trading.on_sale import matches

STAMP = '2026-12-02T00:00:00Z'


class Matching(unittest.TestCase):
    def test_titles(self):
        def hit(title, album, artist='Kanye West'):
            return matches(title, dict(title=album, artist=artist))
        self.assertTrue(hit('Kanye West 侃爷《808s & Heartbreak》CD', '808s & Heartbreak'))
        self.assertTrue(hit('Kanye West 侃爷《808s & Heartbrea', '808s & Heartbreak'))   # 列表截断
        self.assertFalse(hit('Kanye West 侃爷《808s', '808s & Heartbreak'))   # 对上的字太少
        self.assertFalse(hit('Kanye West The College Dropout', '808s & Heartbreak'))
        self.assertTrue(hit('King Crimson Red 日版', 'Red', 'King Crimson'))
        self.assertFalse(hit('Taylor Swift Red', 'Red', 'King Crimson'))   # 短名须对上艺人
        self.assertFalse(hit('任意', '!!!'))


class OnSale(McpCase):
    def setUp(self):
        super().setUp()
        self.store = self.server.RequestHandlerClass.services.store
        self.t = self.token('sync', 'listing:read', 'listing:sync', 'trading:write')
        self.rid, self.other = self.ids['lift-fists'], self.ids['red']
        self.item = '100000000010'
        self.list_it(self.rid, self.item)

    def record(self, rid):
        with closing(self.store.connect()) as db:
            return self.store.get(db, 'records', rid)

    def edit(self, rid, **changes):
        with closing(self.store.connect()) as db, db:
            self.store.put(db, 'records', {**self.store.get(db, 'records', rid), **changes})

    def list_it(self, rid, item):
        reply, data = self.call(self.t, 'record_listing_receipt', dict(
            id=rid, revision=self.record(rid)['revision'], itemId=item, status='online', price='81',
            shipping={'mode': 'free'}, verifiedAt='2026-12-01T00:00:00Z'))
        self.assertFalse(reply['isError'], data)

    def row(self, item=None, title='任意标题', price='70'):
        return dict(itemId=item or self.item, title=title, **({'price': price} if price else {}))

    def check(self, *items, total=None, stamp=STAMP):
        reply, data = self.call(self.t, 'check_on_sale', dict(
            sellerVerified=True, total=len(items) if total is None else total, verifiedAt=stamp, items=list(items)))
        self.assertFalse(reply['isError'], data)
        self.summary = reply['_meta']['obi/summary']
        return data

    def price(self):
        items = self.call(self.t, 'get_xianyu_sync_status', dict(details=True))[1]['items']
        return next(r['price'] for r in items if r['id'] == self.rid)

    def test_updates_price_only(self):
        before = self.record(self.rid)
        data = self.check(self.row())
        change = data['priceChanges'][0]
        self.assertEqual((change['from'], change['to'], data['verified'], data['notSeen']), ('81.00', '70.00', 1, []))
        self.assertEqual(self.price(), '70.00')
        self.assertEqual(self.record(self.rid), before)
        self.assertIn(dict(label='更新价格', value='1 件'), self.summary['fields'])
        self.assertEqual(self.check(self.row())['priceChanges'], [])   # 原样重试

    def test_missing_price_and_old_reading_do_not_overwrite(self):
        self.assertEqual(self.check(self.row(price=None))['verified'], 0)
        old = self.check(self.row(), stamp='2026-11-01T00:00:00Z')
        self.assertEqual([r['reason'] for r in old['needsReview']], ['stale'])
        self.assertEqual(self.price(), '81.00')

    def test_reports_unregistered_and_duplicate(self):
        self.edit(self.rid, title='Sample Heartbreak', artist='Someone')
        self.edit(self.other, title='Another Long Title', artist='Someone')
        data = self.check(self.row(), self.row('900000000001', 'Someone Sample Heartbrea'),
                          self.row('900000000002', 'Someone Another Long Title'), self.row('900000000003', '不是唱片'))
        found = {r['itemId']: r for r in data['unregistered']}
        self.assertTrue(found['900000000001']['duplicate'])
        self.assertEqual(found['900000000001']['sameAlbum'][0]['itemId'], self.item)
        self.assertFalse(found['900000000002']['duplicate'])   # 有一张没登记，不算多挂
        self.assertEqual(found['900000000002']['sameAlbum'][0]['id'], self.other)
        self.assertEqual((found['900000000003']['sameAlbum'], found['900000000003']['duplicate']), ([], False))
        self.assertIn(dict(label='疑似重复', value='1 件'), self.summary['fields'])

    def test_not_seen_needs_complete_list_and_never_unlists(self):
        partial = self.check(total=3)
        self.assertFalse(partial['complete'])
        self.assertNotIn('notSeen', partial)
        self.assertEqual([r['id'] for r in self.check()['notSeen']], [self.rid])
        self.assertTrue(self.record(self.rid)['listed'])

    def test_unlisted_or_sold_copy_is_only_reported(self):
        self.edit(self.rid, listed=False)
        self.assertEqual(self.check(self.row())['needsReview'][0]['reason'], 'not_listed')
        self.edit(self.rid, listed=True, status='sold')
        self.assertEqual(self.check(self.row())['needsReview'][0]['reason'], 'not_in_stock')

    def test_rejects_bad_input_and_scope(self):
        good = dict(sellerVerified=True, total=1, verifiedAt=STAMP, items=[self.row()])
        for bad in (dict(sellerVerified=False), dict(total=0), dict(total=2, items=[self.row(), self.row()]),
                    dict(verifiedAt='2999-01-01T00:00:00Z'), dict(items=[self.row(price='0')]),
                    dict(items=[self.row(title=' ')])):
            reply, data = self.call(self.t, 'check_on_sale', {**good, **bad})
            self.assertTrue(reply['isError'], bad)
            self.assertEqual(data['code'], 'invalid_argument')
        reader = self.token('reader', 'listing:read')
        self.assertEqual(self.call(reader, 'check_on_sale', good)[1]['code'], 'insufficient_scope')
