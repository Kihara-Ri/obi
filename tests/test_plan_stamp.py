"""后台写库不能让待提交的账本计划作废，账目变动仍须拦下（I-023）。"""
from contextlib import closing

from mcp_fixture import McpCase
from server.auth.oauth_device import LIBRARY
from server.shop_brands import CACHE_KEY


class PlanStamp(McpCase):
    def setUp(self):
        super().setUp()
        self.enable_reviews()
        self.store = self.server.RequestHandlerClass.services.store
        self.t = self.token('library', *LIBRARY.split())
        self.rid = self.ids['red']

    def plan(self):
        args = dict(action='sell', ids=[self.rid], gross='50', channel='店面', currency='CNY', date='2026-12-01')
        plan = self.call(self.t, 'manage_sale', dict(input=args))[1]['plan']
        self.approve(plan)
        return plan

    def put(self, key, data):
        with closing(self.store.connect()) as db, db:
            db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', (key, data))

    def commit(self, plan):
        return self.call(self.t, 'manage_sale', dict(plan=plan))[1]

    def test_background_writes_keep_the_plan(self):
        plan = self.plan()
        self.put(CACHE_KEY, '{"新店": {"status": "pending"}}')
        self.store.bind_artist_identity('样本艺人', '11111111-1111-4111-8111-111111111111', '样本艺人', 'single', None)
        saved = self.call(self.t, 'prepare_listing', dict(id=self.rid, price='255'))[1]   # 存定价也不算账目变动
        self.assertEqual(saved['price']['value'], '255.00')
        self.assertTrue(self.commit(plan).get('committed'))

    def test_ledger_changes_still_conflict(self):
        plan = self.plan()
        self.put('reservations-v1', '{"revision": 1, "people": [], "mine": []}')
        self.assertEqual(self.commit(plan)['code'], 'conflict')
        plan = self.plan()
        with closing(self.store.connect()) as db, db:
            row = self.store.get(db, 'records', self.ids['wywh'])
            self.store.put(db, 'records', dict(row, note='别处改过'))
        self.assertEqual(self.commit(plan)['code'], 'conflict')
