"""End-to-end MCP requests with isolated sample copies, no marketplace writes."""
from datetime import datetime, timedelta, timezone
from unittest.mock import patch
from mcp_fixture import McpCase
from tools.seed_samples import open_store

GET = 'get_xianyu_sync_status'
PREP = 'prepare_xianyu_sync'
SAVE = 'commit_xianyu_sync'


class XianyuTests(McpCase):
    def setUp(self):
        super().setUp()
        self.t = self.token('sync','listing:read','listing:sync','trading:write')
        self.rid = self.ids['lift-fists']
        self.item = '100000000010'
        copy = self.ok('get_listing_package', id=self.rid, photos=False)
        self.ok('record_listing_receipt', id=self.rid, itemId=self.item, revision=copy['revision'],
                verifiedAt='2020-01-01T00:00:00Z', status='online', price='81', shipping={'mode':'free'})

    def ok(self, name, **args):
        result, data = self.call(self.t, name, args)
        self.assertFalse(result['isError'],data)
        return data

    def report(self, status='online', **extra):
        plan = self.ok(PREP,force=True)['plan']
        obs = dict(id=self.rid,itemId=self.item,status=status)
        if status == 'online':
            obs['price']='68.9'
        return dict(plan=plan, sellerVerified=True, listComplete=True, observations=[obs], **extra)

    def record(self):
        return next(r for r in self.ok(GET,details=True)['items'] if r['id']==self.rid)

    def test_scope_and_discovery(self):
        instructions = self.rpc(self.t,'initialize',{})['result']['instructions']
        for s in (GET, '只按需同步', '本会话不重复询问'):
            self.assertIn(s,instructions)
        tools = {t['name']:t['description'] for t in self.rpc(self.t,'tools/list')['result']['tools']}
        for s in (PREP, SAVE, '强制刷新', '本会话不重复询问'):
            self.assertIn(s,tools[GET])
        self.assertIn('offline',str(self.rpc(self.t,'prompts/get',{'name':'xianyu_sync'})))
        for scope in ['inventory:read','ledger:read','listing:read']:
            token = self.token(scope,scope)
            data = self.call(token,GET,dict(details=True))[1]
            self.assertIn('lastCompleteAt',data)
            self.assertNotIn('items',data)
            self.assertNotIn('total',data)
            for name in [PREP,SAVE]:
                self.assertEqual(self.call(token,name,{})[1]['code'],'insufficient_scope')

    def test_activity_price_and_end(self):
        info = self.rpc(self.t,'initialize',{})['result']
        self.assertIn('只取活动价',info['instructions'])
        self.ok(SAVE,**self.report('promotion'))
        args = self.report('promotion')
        args['observations'][0]['price'] = '97.50'
        result = self.ok(SAVE,**args)
        self.assertEqual(result['issues'],[])
        self.assertEqual(result['lastAttempt']['result'],'complete')
        self.assertEqual(self.record()['price'],'97.50')
        self.assertEqual(self.record()['status'],'online')
        self.ok(SAVE,**self.report())
        self.assertEqual(self.record()['price'],'68.90')

    def test_complete_price_reuse_and_replay(self):
        args = self.report()
        out = self.ok(SAVE,**args)
        self.assertEqual(out['lastAttempt']['result'],'complete')
        self.assertEqual(self.record()['price'],'68.90')
        reply, replay = self.call(self.t, SAVE, args)
        self.assertEqual(replay, out)
        self.assertEqual(reply['_meta']['obi/receipt']['status'], 'replayed')
        reply, cached = self.call(self.t, PREP, {})
        self.assertEqual(cached['action'], 'reuse')
        self.assertEqual(reply['_meta']['obi/receipt']['status'], 'cached')
        self.assertEqual(self.ok(PREP,force=True)['action'],'check')
        reader = self.token('stock', 'inventory:read')
        status = self.call(reader, 'list_domestic_inventory', {})[1]['xianyuSync']
        self.assertEqual(status, self.call(reader, GET, {})[1])
        self.assertTrue(status['fresh'])
        self.assertEqual(self.call(self.t,SAVE,dict(args,observations=[]))[1]['code'],'conflict')
        future = (datetime.now(timezone.utc)+timedelta(minutes=16)).isoformat()
        with patch('server.trading.xianyu_snapshot.now', return_value=future):
            self.assertFalse(self.ok(GET)['fresh'])

    def test_skips_and_failures_keep_previous_success(self):
        baseline = self.ok(SAVE,**self.report())['lastCompleteAt']
        before = self.record()
        for code in ('no_browser','skipped','login_required','network','verification','account_mismatch'):
            plan = self.ok(PREP,force=True)['plan']
            reply, result = self.call(self.t, SAVE, dict(plan=plan,reason=code))
            self.assertEqual(reply['_meta']['obi/receipt']['status'], result['lastAttempt']['result'])
            self.assertEqual(result['lastCompleteAt'],baseline)
            self.assertEqual(result['lastAttempt']['reason'],code)
            self.assertFalse(self.ok(GET)['fresh'])
            self.assertEqual(self.record(),before)

    def test_uncertain_and_order_do_not_change_stock(self):
        before = self.record()
        for status in ('deleted','review','missing','sold','unknown','conflict','promotion'):
            out = self.ok(SAVE,**self.report(status))
            self.assertEqual(out['issues'][0]['reason'],status)
            self.assertEqual(out['lastAttempt']['result'],'partial')
            self.assertEqual(self.record(),before)
        self.assertFalse(self.ok(SAVE,**self.report())['issues'])

    def test_offline_requires_two_separated_full_checks(self):
        self.ok(SAVE,**dict(self.report('offline'),listComplete=False))
        self.assertTrue(self.record()['listed'])
        self.ok(SAVE,**self.report('offline'))
        self.ok(SAVE,**self.report('offline'))
        self.assertTrue(self.record()['listed'])
        future = (datetime.now(timezone.utc)+timedelta(minutes=6)).isoformat()
        with patch('server.trading.xianyu_sync.now',return_value=future):
            self.ok(SAVE,**self.report('offline'))
        self.assertFalse(self.record()['listed'])
        later = (datetime.now(timezone.utc)+timedelta(minutes=7)).isoformat()
        with patch('server.trading.xianyu_sync.now',return_value=later):
            self.ok(SAVE,**self.report('offline'))
            self.assertFalse(self.record()['listed'])
        later = (datetime.now(timezone.utc)+timedelta(minutes=8)).isoformat()
        with patch('server.trading.xianyu_sync.now',return_value=later):
            self.ok(SAVE,**self.report())
        self.assertTrue(self.record()['listed'])

    def test_partial_and_unmatched(self):
        out = self.ok(SAVE,**dict(self.report(),reason='network',listComplete=False,newItemIds=['99']))
        self.assertEqual(out['lastAttempt']['result'],'partial')
        self.assertEqual(self.record()['price'],'68.90')
        self.assertEqual(out['issues'][0]['reason'],'unmatched')
        self.assertIsNone(out['lastCompleteAt'])
        self.assertEqual(self.ok(GET)['pendingCount'],1)

    def test_bad_inputs_and_other_connection(self):
        args = self.report()
        other = self.token('other','listing:read','listing:sync','trading:write')
        self.assertTrue(self.call(other,SAVE,args)[0]['isError'])
        self.assertTrue(self.call(self.t,SAVE,dict(args,sellerVerified=False))[0]['isError'])
        for patch_ in [dict(itemId='7'),dict(price=12),dict(price='0'),dict(status='sold'),
                       dict(verifiedAt='2010-01-01T00:00:00Z'),dict(verifiedAt='2099-01-01T00:00:00Z')]:
            rows = [dict(args['observations'][0],**patch_)]
            self.assertTrue(self.call(self.t,SAVE,dict(args,observations=rows))[0]['isError'])
        self.assertTrue(self.call(self.t,SAVE,dict(args,reason='no_browser'))[0]['isError'])
        self.assertEqual(self.record()['price'],'81.00')

    def test_concurrent_change_and_duplicate_commit(self):
        first, second = self.report(), self.report()
        old = self.record()
        self.ok('update_listing_status',id=self.rid,itemId=self.item,status='online',price='94',
                revision=old['revision'],verifiedAt='2021-01-01T00:00:00Z')
        result = self.ok(SAVE,**first)
        self.assertEqual(result['issues'][0]['reason'],'conflict')
        self.assertEqual(self.record()['price'],'94.00')
        self.assertEqual(self.call(self.t,SAVE,second)[1]['code'],'conflict')

    def test_unlinked_manual_and_unauthorized_sale(self):
        store = open_store(self.root)
        store.bulk(dict(action='list',ids=[self.ids['wywh']],listing=dict(channel='闲鱼',
                   url='https://www.goofish.com/item?id=9999')))
        result = self.ok(SAVE,**self.report())
        self.assertIn('missing_receipt',[v['reason'] for v in result['issues']])
        self.assertEqual(self.record()['price'],'68.90')
        self.assertIsNone(result['lastCompleteAt'])

    def test_two_clients_share_summary_and_backup_tracks_sync(self):
        other = self.token('second','listing:read','listing:sync','trading:write')
        done = self.ok(SAVE,**self.report())
        result = self.call(other,GET,dict(details=True))[1]
        self.assertEqual(result['lastCompleteAt'],done['lastCompleteAt'])
        self.assertEqual(result['items'][0]['price'],'68.90')
        self.assertEqual(self.call(other,PREP,{})[1]['action'],'reuse')
        self.assertIn('xianyu-sync-v1', open_store(self.root).backup()['settings'])
        self.ok(SAVE,plan=self.ok(PREP,force=True)['plan'],reason='no_browser')
        status = self.call(other,GET,{})[1]
        self.assertFalse(status['fresh'])
        self.assertEqual(status['lastCompleteAt'],done['lastCompleteAt'])

    def test_valid_items_survive_partial_with_sold_and_unobserved(self):
        rid = self.ids['minecraft']
        second = self.ok('get_listing_package',id=rid,photos=False)
        self.ok('record_listing_receipt',id=rid,revision=second['revision'],itemId='98',
                verifiedAt='2020-01-01T00:00:00Z',status='online',price='47',shipping={'mode':'free'})
        args = self.report()
        args['observations'].append(dict(id=rid,itemId='98',status='sold'))
        out = self.ok(SAVE,**args)
        self.assertEqual(out['lastAttempt']['verified'],1)
        self.assertEqual(out['issues'][0]['reason'],'sold')
        self.assertTrue(self.ok('get_listing_package',id=rid,photos=False)['listed'])
        self.assertEqual(self.record()['price'],'68.90')
        again = self.ok(SAVE,**self.report())
        self.assertEqual(again['issues'][0]['reason'],'sold')

    def test_expired_plan_and_order_during_review(self):
        args = self.report()
        with patch('server.operations.operation_refs.time.time',return_value=4102444800):
            self.assertTrue(self.call(self.t,SAVE,args)[0]['isError'])
        self.ok('record_paid_order',orderId='DEMO-ORDER-SYNC',itemId=self.item,date='2026-10-01',gross='68.00')
        out = self.ok(SAVE,**args)
        self.assertEqual(out['issues'][0]['reason'],'conflict')
        self.assertIsNone(out['lastCompleteAt'])
