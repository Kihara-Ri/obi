"""完整管理：免逐次允许直接入账；库存、包裹、销售、买入的操作与撤销和界面走同一套规则。"""
from contextlib import closing
from unittest.mock import patch

from mcp_fixture import McpCase
from server.auth.client_scope_storage import SCOPES


class FullAccessTests(McpCase):
    def setUp(self):
        super().setUp()
        self.svc = self.server.RequestHandlerClass.services
        self.store = self.svc.store
        self.t = self.token('full', *SCOPES)
        self.rid = self.ids['lift-fists']

    def ok(self, name, token=None, **args):
        result, data = self.call(token or self.t, name, args)
        self.assertFalse(result['isError'], (name, data))
        return data

    def refused(self, name, **args):
        result, data = self.call(self.t, name, args)
        self.assertTrue(result['isError'], (name, data))
        return data['message']

    def write(self, name, /, **args):
        plan = self.ok(name, input=args)
        self.assertEqual((plan['approvalRequired'], plan['committed']), (False, False))
        done = self.ok(name, plan=plan['plan'])
        self.assertTrue(done['committed'])
        self.assertEqual(self.ok(name, plan=plan['plan']), done)   # 重发只回放
        return done

    def get(self, rid, table='records'):
        with closing(self.store.connect()) as db:
            return self.store.get(db, table, rid)

    def test_cards_only_where_a_click_is_needed(self):
        def carded(token):
            tools = self.rpc(token, 'tools/list')['result']['tools']
            return {t['name'] for t in tools if '_meta' in t}
        picks = {'choose_wanted_target', 'show_find', 'show_choices', 'withdraw_wanted'}
        self.assertEqual(carded(self.t), picks)
        # 少一项权限就仍要逐次确认，账本写工具保留确认卡片
        partial = carded(self.token('partial', *(set(SCOPES) - {'stock:write'})))
        self.assertLess(picks, partial)
        self.assertIn('manage_sale', partial)
        self.assertFalse({'list_wanted', 'commit_xianyu_sync', 'get_listing_package'} & partial)

    def buy(self, count=1, **extra):
        album = dict(artist='Test artist', title='Test album', manualRelease='1', country='JP', format='CD',
                     packaging='Jewel Case', obi='无侧标')
        album['evidence'] = dict.fromkeys(album, '测试实物')
        item = dict(album=album, price='10', date='2026-01-01', currency='CNY', location='新店', status='overseas', **extra)
        return self.write('record_purchases', items=[item] * count)['ids']

    def test_only_the_whole_level_skips_approval(self):
        almost = self.token('almost', *[s for s in SCOPES if s != 'reserve:repair'])
        plan = self.ok('manage_copies', almost, input=dict(action='delete', ids=[self.rid]))
        self.assertTrue(plan['approvalRequired'])
        result, data = self.call(almost, 'manage_copies', dict(plan=plan['plan']))
        self.assertTrue(result['isError'])
        self.assertIn('等待本人', data['message'])
        self.assertNotEqual(self.get(self.rid)['status'], 'trash')

    def test_stock_moves_and_undo(self):
        rid = self.buy()[0]
        for action, status in (('to_domestic', 'domestic'), ('undo_to_domestic', 'overseas'), ('to_domestic', 'domestic'),
                               ('to_overseas', 'overseas'), ('undo_to_overseas', 'domestic'), ('delete', 'trash')):
            self.write('manage_copies', action=action, ids=[rid])
            self.assertEqual(self.get(rid)['status'], status, action)
        self.assertIn(rid, [r["id"] for r in self.ok("inventory_report", status="trash")["items"]])
        self.assertEqual(self.ok('inventory_report', id=rid)['total'], 0)
        self.write('manage_copies', action='restore', ids=[rid])
        self.assertEqual(self.get(rid)['status'], 'domestic')

    def test_manual_listing(self):
        rid = self.buy()[0]
        self.write('manage_copies', action='list', ids=[rid], channel='店面')
        self.write('manage_copies', action='edit_listing', ids=[rid], urls={rid: 'https://example.com/1'})
        row = self.ok('inventory_report', id=rid)['items'][0]
        self.assertEqual((row['listed'], row['listingChannel'], row['listingUrl']), (True, '店面', 'https://example.com/1'))
        self.write('manage_copies', action='edit_listing', ids=[rid], urls={rid: ''})
        self.assertEqual(self.get(rid)['listingUrl'], '')
        self.assertIn('ids', self.refused('manage_copies', input=dict(action='edit_listing', ids=[rid], urls={self.rid: ''})))
        self.write('manage_copies', action='unlist', ids=[rid])
        self.assertFalse(self.get(rid).get('listed'))

    def test_shipment_undo(self):
        ids = self.buy(2)
        ship = self.write('manage_shipment', action='create', ids=ids, cost='4', currency='CNY', date='2026-01-02', method='测试')['id']
        self.write('manage_shipment', action='arrive', id=ship, date='2026-01-05')
        self.write('manage_shipment', action='undo_arrive', id=ship)
        self.assertEqual(self.get(ids[0])['status'], 'transit')
        self.write('manage_shipment', action='cancel', id=ship)
        self.assertEqual([self.get(i)['status'] for i in ids], ['overseas'] * 2)
        self.assertEqual(self.get(ids[0])['fees'], '0.00')

    def test_sale_undo(self):
        rid = self.buy()[0]
        sell = dict(action='sell', ids=[rid], gross='50', channel='店面', currency='CNY', date='2026-01-06')
        sale = self.write('manage_sale', **sell)['id']
        self.write('manage_sale', action='refund', id=sale, refund='50', returned=True, date='2026-01-07')
        self.write('manage_sale', action='return_postage', id=sale, returnPostage='6')
        self.assertEqual(self.get(sale, 'sales')['returnPostage'], '6.00')
        self.write('manage_sale', action='undo_refund', id=sale)
        self.assertEqual(self.get(rid)['status'], 'shipping')
        self.write('manage_sale', action='cancel', id=sale)
        self.assertEqual((self.get(sale, 'sales')['status'], self.get(rid)['status']), ('cancelled', 'overseas'))

    def test_purchase_edit_matches_the_form(self):
        rid = self.buy()[0]
        old = self.get(rid)
        self.write('manage_purchase', action='edit', id=rid, revision=old['revision'], price='12.5', location='另一家')
        new = self.get(rid)
        self.assertEqual((new['price'], new['location'], new['title']), ('12.50', '另一家', old['title']))
        self.assertIn('变更', self.refused('manage_purchase', input=dict(action='edit', id=rid, revision=old['revision'], price='1')))
        self.write('manage_purchase', action='edit', id=rid, revision=new['revision'], askPrice='80')
        self.assertEqual(self.get(rid)['askPrice'], '80.00')
        self.write('manage_purchase', action='edit', id=rid, revision=new['revision'] + 1, askPrice='')
        self.assertNotIn('askPrice', self.get(rid))

    def test_registered_cost_survives_unless_money_changes(self):
        item = dict(id=self.buy()[0], revision=1, currency='JPY', price='1000', actual='50', date='2026-01-01', location='新店')
        self.store.save(item)
        self.write('manage_purchase', action='edit', id=item['id'], revision=2, location='别处')
        self.assertEqual(self.get(item['id'])['actual'], '50.00')
        self.write('manage_purchase', action='edit', id=item['id'], revision=3, price='1200')
        self.assertEqual(self.get(item['id'])['actual'], '')

    def test_drafts_and_follow_up(self):
        draft = lambda n: self.ok('draft_purchase', items=[dict(artist='Test artist', title=n, price='10', currency='CNY')])['drafts'][0]['id']
        first, second = draft('A'), draft('B')
        self.assertEqual(self.ok('list_purchase_drafts')['total'], 2)
        with patch.object(self.svc, 'shops') as shops:
            self.buy(purchaseDraft=first)
            shops.schedule.assert_called_once_with('新店')       # 和网页保存一样去找新店图标，回放不重复
        self.write('manage_purchase', action='discard_draft', draftId=second)
        self.assertEqual(self.ok('list_purchase_drafts')['total'], 0)
        self.assertIn('草稿', self.refused('manage_purchase', input=dict(action='discard_draft', draftId=first)))

    def test_incomplete_edition_is_refused(self):
        revision = self.get(self.rid)['revision']
        change = dict(pressing='核对', evidence={'pressing': '实物'})
        self.assertIn('还差', self.refused('update_edition', input=dict(id=self.rid, revision=revision, changes=change)))

    def test_wanted_edit_commits_directly(self):
        doc = self.store.change_reservations(dict(action='new_order', customer={'name': '测试客户'}, order={},
            items=[dict(artist='Test', title='Album')], expectedRevision=self.ok('customer_orders')['revision']))
        person = doc['people'][-1]; order = person['orders'][0]; item = order['items'][0]
        expected = dict(id=item['id'], personId=person['id'], orderId=order['id'], artist='Test', title='Album', requirement='', note='')
        done = self.ok('edit_wanted', expected=expected, revision=doc['revision'], changes={'note': '要全新'})
        self.assertEqual((done['pending'], done['committed'], done['revision']), (False, True, doc['revision'] + 1))
        self.assertTrue(self.store.wanted_text_reviewed(item['id']))
