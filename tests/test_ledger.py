import json, tempfile, unittest, base64
from pathlib import Path
from decimal import Decimal
from datetime import date, timedelta
from unittest.mock import patch
from domain import clean_record, cost, allocate, ValidationError
from storage import Store, SCHEMA
from rates import RateService

class FakeRates:
    """Deterministic per-100 rate for tests; unknown dates → None."""
    def __init__(self, table): self.table=dict(table)
    def get(self, day): return self.table.get(str(day)[:10])
    peek = get
    def resolve(self, day):
        value = self.get(day)
        return {'requestedDate': day, 'quoteDate': day if value else None, 'rate': value,
                'status': 'exact' if value else 'unavailable', 'source': 'fixture',
                'checkedAt': None, 'provisional': False}
    quote = resolve
    def snapshot(self, days): return {d: self.quote(d) for d in days}
    def cache_key(self): return tuple(sorted(self.table.items()))
    def needed_dates(self, days): return [d for d in days if d not in self.table]
    def warm(self, days): pass
    def status(self): return {'days': len(self.table), 'latest': max(self.table) if self.table else None}

class LedgerTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.store=Store(Path(self.tmp.name)/'db.sqlite3', FakeRates({'2026-09-07':'4.8','2026-01-22':'4.4'}))
    def tearDown(self):self.tmp.cleanup()
    def buy(self, **kw):
        d={'title':'测试专辑','artist':'艺人','date':'2026-09-07','price':'2000','currency':'JPY','fees':'10',**kw}
        return self.store.save(d)['ids'][0]
    def ledger(self):return {k:v for k,v in self.store.backup().items() if k!='createdAt'}  # 导出时间会跨秒
    def record(self,id):return next(r for r in self.store.state()['records'] if r['id']==id)
    def sell(self,ids,**kw):return self.store.sell({'ids':ids,'gross':'160','fees':'10','date':'2026-09-07',**kw})['id']
    def sale(self,id):return next(s for s in self.store.state()['sales'] if s['id']==id)
    def ship(self,ids,**kw):return self.store.ship({'ids':ids,'method':'EMS','cost':'30','date':'2026-09-07',**kw})['id']
    # ── cost model ──
    def test_auto_rate_cost(self):
        id=self.buy();self.assertEqual(self.record(id)['cost'],'106.00')
    def test_edition_roundtrip(self):
        id=self.buy(version='纸盒',pressing='日版',obi='无侧标');r=self.record(id)
        self.assertEqual(r['version'],'纸盒');self.assertEqual(r['pressing'],'日版');self.assertEqual(r['obi'],'无侧标')
        self.assertEqual(self.record(self.buy())['version'],'')
        self.assertEqual(self.record(self.buy())['pressing'],'')
    def test_obi_state_independent_of_musicbrainz_edition_and_pressing(self):
        # Different physical copies of the same release may differ in whether
        # the Obi is present; do not derive it from country or release ID.
        release={'barcode':'4988013047105',
                 'musicBrainzReleaseId':'11111111-1111-4111-8111-111111111111'}
        first = self.buy(pressing='', obi='带侧标', releaseInfo=release)
        second = self.buy(pressing='日版', obi='无侧标', releaseInfo=release)
        self.assertEqual(self.record(first)['obi'], '带侧标')
        self.assertEqual(self.record(second)['obi'], '无侧标')
        original = self.record(first)
        self.store.save({'id':first, 'revision':original['revision'], 'obi':'无侧标'})
        changed = self.record(first)
        self.assertEqual(changed['obi'], '无侧标')
        self.assertEqual(changed['pressing'], '')
        self.assertEqual(changed['releaseInfo']['musicBrainzReleaseId'], release['musicBrainzReleaseId'])

    def test_photos_roundtrip(self):
        jpeg='data:image/jpeg;base64,'+base64.b64encode(b'\xff\xd8fakejpegbytes').decode()
        pid=self.buy(photos=[jpeg,jpeg])
        r=self.record(pid);self.assertEqual(r['photoCount'],2)
        d=self.store.photos_dir/pid;self.assertEqual(len(list(d.iterdir())),2)
        self.store.save({'id':pid,'revision':self.record(pid)['revision'],'photos':[0,jpeg]})
        self.assertEqual(self.record(pid)['photoCount'],2)
        self.assertEqual(sorted(p.name for p in d.iterdir()),['0.jpg','1.jpg'])
        self.store.save({'id':pid,'revision':self.record(pid)['revision'],'photos':[]})
        self.assertEqual(self.record(pid)['photoCount'],0);self.assertFalse(d.exists())
        with self.assertRaises(ValidationError):
            self.store.save({'title':'x','artist':'y','date':'2026-09-07','price':'1','currency':'JPY','photos':['data:text/html;base64,AAAA']})
        self.assertEqual(self.record(self.buy())['photoCount'],0)
    def test_cover_roundtrip(self):
        png='data:image/png;base64,'+base64.b64encode(b'\x89PNGfakecover').decode()
        rid=self.buy(cover=png)
        r=self.record(rid)
        self.assertTrue(r['cover'].startswith('/api/cover/'));self.assertTrue(r['cover'].endswith('.png'))
        f=self.store.covers_dir/r['cover'].rsplit('/',1)[1]
        self.assertEqual(f.read_bytes(),b'\x89PNGfakecover')
        # 内容寻址：同一张图全库共用一个文件
        rid2=self.buy(cover=png)
        self.assertEqual(self.record(rid2)['cover'],r['cover'])
        # 编辑不带封面 → 引用原样保留；审计快照里只有引用没有 base64
        self.store.save({'id':rid,'revision':self.record(rid)['revision'],'note':'x'})
        self.assertEqual(self.record(rid)['cover'],r['cover'])
        with self.store.connect() as db:
            rows=[row[0] for row in db.execute('SELECT data FROM audit ORDER BY id DESC LIMIT 2')]
        self.assertFalse(any('base64' in row for row in rows))
        # 换封面 → 新引用
        png2='data:image/png;base64,'+base64.b64encode(b'\x89PNGothercover').decode()
        self.store.save({'id':rid,'revision':self.record(rid)['revision'],'cover':png2})
        self.assertNotEqual(self.record(rid)['cover'],r['cover'])
        with self.assertRaises(ValidationError):
            self.store.save({'title':'x','artist':'y','date':'2026-09-07','price':'1','currency':'JPY','cover':'data:image/gif;base64,AAAA'})
    def test_schema4_migration_covers_and_audit(self):
        # 直接入库旧 schema-3 形态（data URL 封面 + 审计整图快照），重开库触发一次性迁移
        png='data:image/png;base64,'+base64.b64encode(b'\x89PNGlegacy'+b'0'*4096).decode()
        legacy={'id':'legacy1','title':'旧','artist':'数据','cover':png,'revision':1,'createdAt':'2026-01-01',
                'status':'domestic','currency':'CNY','price':'','fees':'0.00','actual':'','date':''}
        path=Path(self.tmp.name)/'db.sqlite3'
        with self.store.connect() as db:
            db.execute("INSERT OR REPLACE INTO meta VALUES('schema','3')")
            db.execute('INSERT INTO records(id,data) VALUES(?,?)',('legacy1',json.dumps(legacy)))
            db.execute('INSERT INTO audit(at,action,data) VALUES(?,?,?)',
                       ('2026-01-01','修改专辑',json.dumps({'id':'legacy1','before':legacy})))
        before=path.stat().st_size
        store=Store(path)
        r=next(x for x in store.state()['records'] if x['id']=='legacy1')
        self.assertTrue(r['cover'].startswith('/api/cover/'))
        f=store.covers_dir/r['cover'].rsplit('/',1)[1]
        self.assertEqual(f.read_bytes(),b'\x89PNGlegacy'+b'0'*4096)
        with store.connect() as db:
            self.assertEqual(db.execute("SELECT data FROM meta WHERE key='schema'").fetchone()[0],'4')
            audit=json.loads(db.execute('SELECT data FROM audit').fetchone()[0])
        self.assertNotIn('cover',audit['before'])
        self.assertLess(path.stat().st_size,before)  # VACUUM 收回了被剔除的体积
    def test_new_jpy_overseas_cny_domestic(self):
        j=self.buy();c=self.buy(currency='CNY',price='100',date='2026-09-07')
        self.assertEqual(self.record(j)['status'],'overseas');self.assertEqual(self.record(c)['status'],'domestic')
    def test_missing_rate_or_price_is_unknown_cost(self):
        a=self.buy(date='1999-01-01');b=self.buy(price='')
        self.assertIsNone(self.record(a)['cost']);self.assertIsNone(self.record(b)['cost'])
    def test_actual_priority_beats_rate(self):
        id=self.buy(actual='102.25');r=self.record(id)
        self.assertEqual(r['cost'],'112.25');self.assertNotIn('rate',r)
    def test_purchase_postage_and_coupon_in_purchase_currency(self):
        r=self.record(self.buy(price='2000',buyPostage='500',coupon='300'))
        # (2000 + 500 − 300) 円 × 4.8 / 100 + 10 = 115.60
        self.assertEqual(r['cost'],'115.60');self.assertEqual((r['buyPostage'],r['coupon']),('500.00','300.00'))
        c=self.record(self.buy(currency='CNY',price='100',buyPostage='12',coupon='20'))
        self.assertEqual(c['cost'],'102.00')
    def test_purchase_extras_default_zero_and_actual_still_wins(self):
        r=self.record(self.buy());self.assertEqual((r['buyPostage'],r['coupon'],r['cost']),('0.00','0.00','106.00'))
        a=self.record(self.buy(buyPostage='500',actual='90'))
        self.assertEqual(a['cost'],'100.00')
    def test_purchase_extras_validation(self):
        for kw in [{'coupon':'3000'},{'price':'','buyPostage':'100'},{'coupon':'-1'}]:
            with self.assertRaises(ValidationError):self.buy(**kw)
    def test_cny(self):self.assertEqual(self.record(self.buy(currency='CNY',price='100',date='2026-09-07'))['cost'],'110.00')
    def test_decimal_half_up(self):
        self.assertEqual(self.record(self.buy(price='1',fees='0'))['cost'],'0.05')
    def test_invalid_inputs(self):
        for kw in [{'price':'-1'},{'price':'NaN'},{'date':'2026-99-01'}]:
            with self.assertRaises(ValidationError):self.buy(**kw)
    def test_duplicate_purchase_independent(self):
        a=self.buy();b=self.buy(price='1000');sid=self.sell([a])
        self.assertEqual(self.record(b)['status'],'overseas');self.assertEqual(self.record(b)['cost'],'58.00')
    # ── sale lifecycle: shipping → complete ──
    def test_sell_then_receive(self):
        id=self.buy();sid=self.sell([id])
        self.assertEqual(self.record(id)['status'],'shipping');self.assertEqual(self.sale(sid)['status'],'shipping')
        self.assertEqual(self.sale(sid)['items'][0]['profit'],'44.00')  # 预估利润
        self.store.sale_action({'id':sid,'action':'receive','date':'2026-09-20'})
        s=self.sale(sid);self.assertEqual(s['status'],'complete');self.assertEqual(s['receivedDate'],'2026-09-20')
        self.assertEqual(self.record(id)['status'],'sold')
    def test_sell_rejects_complete_status(self):
        with self.assertRaises(ValidationError):self.store.sell({'ids':[self.buy()],'gross':'10','fees':'0','date':'2026-09-07','status':'complete'})
    def test_postage_reduces_net(self):
        id=self.buy();sid=self.sell([id],postage='5')
        self.assertEqual(self.sale(sid)['items'][0]['net'],'145.00')
    def test_no_actions_after_receive(self):
        sid=self.sell([self.buy()]);self.store.sale_action({'id':sid,'action':'receive','date':'2026-09-08'})
        for act in ({'action':'refund','refund':'150','date':'2026-09-09','unshipped':True},{'action':'cancel'},{'action':'receive','date':'2026-09-09'}):
            with self.assertRaises(ValidationError):self.store.sale_action({'id':sid,**act})
    def test_double_sale_rejected(self):
        id=self.buy();self.sell([id]);
        with self.assertRaises(ValidationError):self.sell([id])
        self.assertEqual(len(self.store.state()['sales']),1)
    def test_update_sale_costs_shipping_and_complete(self):
        rid=self.buy(currency='CNY',price='80',fees='0')
        sid=self.sell([rid],gross='100',fees='0',postage='5')
        self.store.update_sale({'id':sid,'fees':'2.10','postage':'5.56'})
        self.assertEqual(self.sale(sid)['items'][0]['net'],'92.34')
        self.assertEqual(self.sale(sid)['items'][0]['profit'],'12.34')
        self.assertEqual(self.record(rid)['status'],'shipping')
        self.store.sale_action({'id':sid,'action':'receive','date':'2026-09-20'})
        before=self.sale(sid);record=self.record(rid)
        self.store.update_sale({'id':sid,'fees':'3.10','postage':'6.56','gross':'999','date':'2026-01-01','currency':'JPY'})
        after=self.sale(sid)
        for key in ('id','status','receivedDate','gross','date','currency','channel','createdAt'):
            self.assertEqual(after[key],before[key])
        self.assertEqual(after['items'][0]['net'],'90.34')
        self.assertEqual(after['items'][0]['profit'],'10.34')
        self.assertEqual(self.record(rid),record)
        self.store.update_sale({'id':sid,'fees':'0','postage':'0'})
        self.assertEqual(self.sale(sid)['items'][0]['net'],'100.00')
        self.assertEqual(self.store.state()['audit'][-1]['action'],'修改销售费用')
    def test_update_sale_costs_jpy_allocations_conserve_totals(self):
        ids=[self.buy() for _ in range(3)]
        sid=self.sell(ids,currency='JPY',gross='3000',fees='0',postage='0')
        self.store.update_sale({'id':sid,'fees':'109','postage':'161'})
        s=self.sale(sid)
        self.assertEqual((s['feesOriginal'],s['fees']),('109.00','5.23'))
        self.assertEqual((s['postageOriginal'],s['postage']),('161.00','7.73'))
        for key in ('fees','postage','feesOriginal','postageOriginal'):
            self.assertEqual(sum(Decimal(i[key]) for i in s['items']),Decimal(s[key]))
        self.assertEqual(sum(Decimal(i['net']) for i in s['items']),Decimal('131.04'))
        self.store.sale_action({'id':sid,'action':'receive','date':'2026-09-20'})
        self.store.update_sale({'id':sid,'fees':'108'})
        self.assertEqual(self.sale(sid)['fees'],'5.18')  # 售出日 4.8，非到账日
        self.assertEqual(self.sale(sid)['postageOriginal'],'161.00')
    def test_update_sale_costs_unknown_cost_stays_unknown(self):
        sid=self.sell([self.buy(price='')])
        self.store.update_sale({'id':sid,'fees':'2.10'})
        self.assertIsNone(self.sale(sid)['items'][0]['profit'])
    def test_update_sale_costs_validation_is_atomic(self):
        sid=self.sell([self.buy()]);before=self.ledger()
        for fees,postage in (('1','-1'),('NaN','0'),('Infinity','0'),('','0'),('1000000001','0')):
            with self.assertRaises(ValidationError):
                self.store.update_sale({'id':sid,'fees':fees,'postage':postage})
            self.assertEqual(self.ledger(),before)
    def test_update_sale_costs_rejects_processed_sales_and_disabled_module(self):
        for action in ('cancel','refund'):
            sid=self.sell([self.buy()])
            self.store.sale_action({'id':sid,'action':action,'refund':'160','date':'2026-09-08'})
            before=self.ledger()
            with self.assertRaises(ValidationError):self.store.update_sale({'id':sid,'fees':'1'})
            self.assertEqual(self.ledger(),before)
        sid=self.sell([self.buy()])
        self.store.set_modules({'acquisition':True,'trading':False,'circulation':True})
        with self.assertRaises(ValidationError):self.store.update_sale({'id':sid,'fees':'1'})
    def test_update_sale_costs_missing_rate_does_not_change_sale(self):
        sid=self.sell([self.buy()],currency='JPY',gross='1000',fees='100',postage='50')
        legacy=self.store.backup()
        for sale in legacy['sales']: sale.pop('rateQuote', None)
        self.store.restore_backup(legacy)
        before=self.ledger();self.store.rates=FakeRates({})
        with self.assertRaises(ValidationError):self.store.update_sale({'id':sid,'fees':'109'})
        self.assertEqual(self.ledger(),before)
        # 原费用未变化时无须重算，保留已入账的历史折算金额。
        self.store.update_sale({'id':sid,'fees':'100','postage':'50'})
        self.assertEqual(self.sale(sid)['fees'],'4.80')
    def test_sale_cancel_restores_previous_status(self):
        id=self.buy();sid=self.sell([id]);self.store.sale_action({'id':sid,'action':'cancel'})
        self.assertEqual(self.record(id)['status'],'overseas');self.assertEqual(self.sale(sid)['status'],'cancelled')
    def test_refund_only_while_shipping(self):
        id=self.buy();sid=self.sell([id]);self.store.sale_action({'id':sid,'action':'refund','refund':'160','date':'2026-09-08','returned':True})
        self.assertEqual(self.record(id)['status'],'domestic');self.assertEqual(self.sale(sid)['items'][0]['profit'],'-10.00')
    # ── sale currency: 日元售出按售出日汇率折算人民币，原币留存 ──
    def test_sell_jpy_converts_and_keeps_original(self):
        id=self.buy()  # 成本 2000円@4.8+10 = 106.00
        sid=self.sell([id],currency='JPY',gross='1000',fees='100',postage='50')
        s=self.sale(sid)
        self.assertEqual(s['currency'],'JPY')
        self.assertEqual(s['grossOriginal'],'1000.00');self.assertEqual(s['gross'],'48.00')
        self.assertEqual(s['feesOriginal'],'100.00');self.assertEqual(s['fees'],'4.80')
        self.assertEqual(s['postageOriginal'],'50.00');self.assertEqual(s['postage'],'2.40')
        it=s['items'][0]
        self.assertEqual(it['grossOriginal'],'1000.00');self.assertEqual(it['gross'],'48.00')
        self.assertEqual(it['net'],'40.80');self.assertEqual(it['profit'],'-65.20')
    def test_sell_jpy_allocation_conserves_totals(self):
        ids=[self.buy(),self.buy()]
        sid=self.sell(ids,currency='JPY',gross='1001')
        s=self.sale(sid)
        self.assertEqual(s['gross'],'48.05')  # 1001×4.8/100 = 48.048 → 48.05
        self.assertEqual(sum(Decimal(i['gross']) for i in s['items']),Decimal('48.05'))
        self.assertEqual(sum(Decimal(i['grossOriginal']) for i in s['items']),Decimal('1001'))
    def test_sell_jpy_requires_rate(self):
        id=self.buy()
        with self.assertRaises(ValidationError):self.sell([id],currency='JPY',gross='1000',date='1999-01-01')
        self.assertEqual(self.record(id)['status'],'overseas')  # 失败不落任何写
    def test_sell_cny_stores_no_originals(self):
        id=self.buy(currency='CNY',price='100',date='2026-09-07')
        sid=self.sell([id]);s=self.sale(sid)
        self.assertEqual(s['currency'],'CNY')
        self.assertNotIn('grossOriginal',s);self.assertNotIn('grossOriginal',s['items'][0])
    def test_allocation_conserves_cents(self):
        for cents in range(1,100):
            total=Decimal(cents)/100;parts=allocate(total,[1,2,3]);self.assertEqual(sum(map(Decimal,parts)),total)
    def test_batch_buy_fee_allocation(self):
        item={'title':'A','artist':'B','date':'2026-09-07','price':'100','currency':'CNY'}
        self.store.save({'items':[item,item,item],'batchFees':'1','allocation':'equal'})
        self.assertEqual(sum(Decimal(r['cost']) for r in self.store.state()['records']),Decimal('301'))
    def test_batch_atomic(self):
        with self.assertRaises(ValidationError):self.store.save({'items':[{'title':'ok','artist':'A','date':'2026-09-07','price':10,'currency':'CNY'},{'title':''}]})
        self.assertEqual(self.store.state()['records'],[])
    # ── shipments ──
    def test_ship_adds_fee_share_and_status(self):
        a=self.buy();b=self.buy(price='1000')
        sid=self.ship([a,b])
        ra,rb=self.record(a),self.record(b)
        self.assertEqual(ra['fees'],'25.00');self.assertEqual(rb['fees'],'25.00')  # 30/2
        self.assertEqual(ra['status'],'transit');self.assertEqual(rb['status'],'transit')
        sh=next(s for s in self.store.state()['shipments'] if s['id']==sid)
        self.assertEqual(sh['status'],'transit');self.assertEqual(sh['cost'],'30.00')
    def test_ship_cost_in_album_cost(self):
        a=self.buy();self.ship([a])
        # 2000*4.8/100 + 10 + 运费30（单张不均摊）= 136.00
        self.assertEqual(self.record(a)['cost'],'136.00')
    def test_ship_requires_overseas(self):
        c=self.buy(currency='CNY',price='100',date='2026-09-07')
        with self.assertRaises(ValidationError):self.ship([c])
    def test_ship_jpy_converts_at_day_rate(self):
        a=self.buy();b=self.buy()
        sid=self.ship([a,b],currency='JPY',cost='1000')  # 1000円 × 4.8/100 = ¥48
        sh=next(s for s in self.store.state()['shipments'] if s['id']==sid)
        self.assertEqual(sh['cost'],'48.00')
        self.assertEqual(sh['currency'],'JPY');self.assertEqual(sh['costOriginal'],'1000.00')
        self.assertEqual(self.record(a)['fees'],'34.00')  # 买入 fees 10 + 均摊 24
        self.assertEqual([i['feeOriginal'] for i in sh['items']],['500.00','500.00'])  # 日元原额分摊
    def test_ship_jpy_without_rate_rejected(self):
        a=self.buy()
        with self.assertRaises(ValidationError):self.ship([a],currency='JPY',cost='100',date='2026-02-01')
    def test_shipment_edit_currency_recalculates(self):
        a=self.buy();sid=self.ship([a])  # 默认人民币 30 → fees 40
        self.store.update_shipment({'id':sid,'currency':'JPY','cost':'1000'})
        sh=next(s for s in self.store.state()['shipments'] if s['id']==sid)
        self.assertEqual(sh['cost'],'48.00');self.assertEqual(sh['costOriginal'],'1000.00')
        self.assertEqual(sh['items'][0]['feeOriginal'],'1000.00')
        self.assertEqual(self.record(a)['fees'],'58.00')  # 40 + 48 − 30
        self.assertEqual(self.record(a)['cost'],'154.00')  # 96 折算 + 58 fees
    def sh(self,sid): return next(s for s in self.store.state()['shipments'] if s['id']==sid)
    def test_shipment_add_keeps_total_and_resplits(self):
        a=self.buy();b=self.buy();c=self.buy()
        sid=self.ship([a,b],currency='JPY',cost='1000')  # ¥48 → 24/张
        self.store.update_shipment({'id':sid,'add':[c]})
        sh=self.sh(sid)
        self.assertEqual(sh['cost'],'48.00');self.assertEqual(sh['costOriginal'],'1000.00')
        self.assertEqual(sum(Decimal(i['fee']) for i in sh['items']),Decimal('48.00'))
        self.assertEqual(sum(Decimal(i['feeOriginal']) for i in sh['items']),Decimal('1000.00'))
        self.assertEqual([self.record(x)['status'] for x in (a,b,c)],['transit']*3)
        self.assertEqual(self.record(c)['shipmentId'],sid)
        self.assertEqual(sum(Decimal(self.record(x)['fees']) for x in (a,b,c)),Decimal('30')+Decimal('48'))  # 买入 fees 10×3 + 运费
    def test_shipment_add_with_new_cost_and_remove(self):
        a=self.buy();b=self.buy();c=self.buy();sid=self.ship([a,b])  # 30
        self.store.update_shipment({'id':sid,'add':[c],'cost':'60','currency':'CNY'})
        self.assertEqual(self.record(c)['fees'],'30.00')  # 10 + 60/3 − 0
        self.store.update_shipment({'id':sid,'remove':[a]})
        ra=self.record(a);self.assertEqual(ra['status'],'overseas');self.assertNotIn('shipmentId',ra);self.assertEqual(ra['fees'],'10.00')
        self.assertEqual(self.record(b)['fees'],'40.00')  # 60/2 + 10
        self.assertEqual(len(self.sh(sid)['items']),2)
    def test_shipment_item_edit_rules(self):
        a=self.buy();b=self.buy();c=self.buy(currency='CNY',price='100',date='2026-09-07');sid=self.ship([a])
        with self.assertRaises(ValidationError):self.store.update_shipment({'id':sid,'add':[c]})      # 非海外库存
        with self.assertRaises(ValidationError):self.store.update_shipment({'id':sid,'remove':[a]})   # 不能清空
        with self.assertRaises(ValidationError):self.store.update_shipment({'id':sid,'remove':[b]})   # 不在包裹里
        self.store.shipment_action({'id':sid,'action':'arrive','date':'2026-09-18'})
        with self.assertRaises(ValidationError):self.store.update_shipment({'id':sid,'add':[b]})      # 已签收
        self.assertEqual(self.record(b)['status'],'overseas')
    def test_arrive_then_rollback(self):
        a=self.buy();sid=self.ship([a])
        self.store.shipment_action({'id':sid,'action':'arrive','date':'2026-09-18'})
        self.assertEqual(self.record(a)['status'],'domestic')
        sh=next(s for s in self.store.state()['shipments'] if s['id']==sid)
        self.assertEqual(sh['status'],'arrived');self.assertEqual(sh['arrivedDate'],'2026-09-18')
        self.store.shipment_action({'id':sid,'action':'undo_arrive'})
        self.assertEqual(self.record(a)['status'],'transit')
        sh=next(s for s in self.store.state()['shipments'] if s['id']==sid)
        self.assertEqual(sh['status'],'transit');self.assertEqual(sh['arrivedDate'],'')
    def test_rollback_blocked_when_sold(self):
        a=self.buy();sid=self.ship([a])
        self.store.shipment_action({'id':sid,'action':'arrive','date':'2026-09-18'})
        sale_id=self.sell([a])
        with self.assertRaises(ValidationError):self.store.shipment_action({'id':sid,'action':'undo_arrive'})
        self.store.sale_action({'id':sale_id,'action':'cancel'})
        self.store.shipment_action({'id':sid,'action':'undo_arrive'})  # now ok
        self.assertEqual(self.record(a)['status'],'transit')
    def test_cancel_shipment_reverts_fees(self):
        a=self.buy();sid=self.ship([a])
        self.assertEqual(self.record(a)['cost'],'136.00')
        self.store.shipment_action({'id':sid,'action':'cancel'})
        r=self.record(a)
        self.assertEqual(r['status'],'overseas');self.assertEqual(r['fees'],'10.00');self.assertEqual(r['cost'],'106.00')
        self.assertNotIn('shipmentId',r)
    def test_update_shipment_cost_reallocates(self):
        a=self.buy();b=self.buy(price='1000');sid=self.ship([a,b])
        self.store.update_shipment({'id':sid,'cost':'50','method':'船运'})
        self.assertEqual(self.record(a)['fees'],'35.00');self.assertEqual(self.record(b)['fees'],'35.00')
    def test_to_overseas_bulk(self):
        c=self.buy(currency='CNY',price='100',date='2026-09-07')
        self.store.bulk({'action':'to_overseas','ids':[c]})
        self.assertEqual(self.record(c)['status'],'overseas')
        with self.assertRaises(ValidationError):self.store.bulk({'action':'to_overseas','ids':[c]})
    def test_to_domestic_manual_and_undo(self):
        a=self.buy()
        self.assertEqual(self.record(a)['status'],'overseas')
        self.store.bulk({'action':'to_domestic','ids':[a]})
        self.assertEqual(self.record(a)['status'],'domestic')
        with self.assertRaises(ValidationError):self.store.bulk({'action':'to_domestic','ids':[a]})
        self.store.bulk({'action':'undo_to_domestic','ids':[a]})
        self.assertEqual(self.record(a)['status'],'overseas')
    def test_to_domestic_blocked_in_transit(self):
        a=self.buy();self.ship([a])
        with self.assertRaises(ValidationError):self.store.bulk({'action':'to_domestic','ids':[a]})
    def test_delete_blocked_in_transit(self):
        a=self.buy();self.ship([a])
        with self.assertRaises(ValidationError):self.store.bulk({'action':'delete','ids':[a]})
    # ── 上架标记（国内库存的附加标记，只经 bulk 写入）──
    def test_listed_mark_roundtrip(self):
        c=self.buy(currency='CNY',price='100',date='2026-09-07')
        self.assertNotIn('listed',self.record(c))
        self.store.bulk({'action':'list','ids':[c]})
        self.assertTrue(self.record(c)['listed'])
        sid=self.sell([c])  # 上架中的专辑照常售出
        self.assertEqual(self.record(c)['status'],'shipping')
        self.store.sale_action({'id':sid,'action':'cancel'})
        r=self.record(c)
        self.assertEqual(r['status'],'domestic');self.assertTrue(r['listed'])  # 撤销后标记保留
        self.store.bulk({'action':'unlist','ids':[c]})
        self.assertNotIn('listed',self.record(c))
    def test_listed_overseas_too(self):
        j=self.buy()  # 海外库存（如メルカリ在售）
        self.store.bulk({'action':'list','ids':[j]})
        self.assertTrue(self.record(j)['listed'])
        sid=self.sell([j])  # 海外上架中直接售出
        self.assertEqual(self.record(j)['status'],'shipping')
        self.store.sale_action({'id':sid,'action':'cancel'})
        r=self.record(j)
        self.assertEqual(r['status'],'overseas');self.assertTrue(r['listed'])
        self.store.bulk({'action':'unlist','ids':[j]})
        self.assertNotIn('listed',self.record(j))
    def test_listed_rejected_off_inventory(self):
        a=self.buy();shid=self.ship([a])
        with self.assertRaises(ValidationError):self.store.bulk({'action':'list','ids':[a]})  # 在途
        self.store.shipment_action({'id':shid,'action':'arrive','date':'2026-09-18'})
        sid=self.sell([a]);self.store.sale_action({'id':sid,'action':'receive','date':'2026-09-20'})
        with self.assertRaises(ValidationError):self.store.bulk({'action':'list','ids':[a]})  # 已售出
        b=self.buy();self.store.bulk({'action':'delete','ids':[b]})
        with self.assertRaises(ValidationError):self.store.bulk({'action':'list','ids':[b]})  # 回收站
    def test_listed_not_writable_via_save(self):
        c=self.buy(currency='CNY',price='100',date='2026-09-07')
        self.store.bulk({'action':'list','ids':[c]})
        r=dict(self.record(c));r['listed']=False
        self.store.save(r)
        self.assertTrue(self.record(c)['listed'])  # 编辑表单改不了上架标记
        self.assertNotIn('listed',self.record(self.buy(currency='CNY',price='100',date='2026-09-07')))
    def test_to_overseas_clears_listed(self):
        c=self.buy(currency='CNY',price='100',date='2026-09-07')
        self.store.bulk({'action':'list','ids':[c]})
        self.store.bulk({'action':'to_overseas','ids':[c]})
        r=self.record(c)
        self.assertEqual(r['status'],'overseas');self.assertNotIn('listed',r)
    def test_undo_to_overseas_restores_shipment_and_listing(self):
        a=self.buy();sid=self.ship([a])
        self.store.shipment_action({'id':sid,'action':'arrive','date':'2026-09-18'})
        self.store.bulk({'action':'list','ids':[a]})
        self.store.bulk({'action':'to_overseas','ids':[a]})
        self.assertEqual(self.record(a)['status'],'overseas')
        self.store.bulk({'action':'undo_to_overseas','ids':[a]})
        r=self.record(a)
        self.assertEqual(r['status'],'domestic');self.assertEqual(r['shipmentId'],sid);self.assertTrue(r['listed'])
    def test_undo_to_overseas_refuses_after_later_change(self):
        c=self.buy(currency='CNY',price='100',date='2026-09-07')
        self.store.bulk({'action':'to_overseas','ids':[c]})
        self.store.bulk({'action':'list','ids':[c]})  # 之后又有变动
        with self.assertRaises(ValidationError):self.store.bulk({'action':'undo_to_overseas','ids':[c]})
        with self.assertRaises(ValidationError):self.store.bulk({'action':'undo_to_overseas','ids':[self.buy()]})
    def test_csv_export_lists_listed(self):
        from server.export_csv import albums_csv
        c=self.buy(currency='CNY',price='100',date='2026-09-07')
        self.store.bulk({'action':'list','ids':[c], 'listing': {'channel': '示例二手平台',
                                                             'url': 'https://example.com/item/1'}})
        rows=albums_csv(self.store.state()).decode().splitlines()
        self.assertIn('上架',rows[0]);self.assertIn(',是,',rows[1])
        self.assertNotIn('上架描述', rows[0])
        self.assertIn(',示例二手平台,https://example.com/item/1,', rows[1])
    # ── misc ──
    def test_edit_conflict_and_profit_recalc(self):
        id=self.buy();r=self.record(id);sid=self.sell([id]);
        with self.assertRaises(ValidationError):self.store.save(r)
        r=self.record(id);self.store.save({**r,'price':'2500'});self.assertEqual(self.sale(sid)['items'][0]['profit'],'20.00')
    def test_rate_fields_never_persist(self):
        id=self.buy();r=dict(self.record(id));r['rate']='9.9'
        self.store.save(r);self.assertEqual(self.record(id)['cost'],'106.00')
    def test_backup_restore_roundtrip_with_shipments(self):
        a=self.buy();b=self.buy(price='1000');self.ship([a])
        sid=self.sell([b]);self.store.sale_action({'id':sid,'action':'receive','date':'2026-09-20'})
        backup=self.store.backup();self.assertEqual(len(backup['shipments']),1)
        self.buy(title='extra');self.store.restore_backup(backup)
        restored=self.store.backup()
        self.assertEqual(restored['records'],backup['records']);self.assertEqual(restored['sales'],backup['sales']);self.assertEqual(restored['shipments'],backup['shipments'])
    def test_legacy_schema1_backup_upgrades(self):
        legacy={'format':'album-ledger','schema':1,'createdAt':'2026-09-01T00:00:00',
            'records':[{'id':'a1','title':'T','artist':'A','date':'2026-01-01','price':'1000.00','currency':'JPY','rate':'4.7','actual':'','fees':'0.00','note':'','tradeNote':'','version':'','condition':'','tag':'','storage':'','releaseYear':'','rawRemark':'','cover':'','status':'review','revision':1,'createdAt':'2026-09-01T00:00:00'}],
            'sales':[{'id':'s1','date':'2026-02-01','receivedDate':'2026-02-01','status':'pending','gross':'80','fees':'2','note':'','channel':'闲鱼','items':[{'recordId':'a1','gross':'80','fees':'2','refund':'0'}]}],
            'audit':[],'settings':{}}
        self.store.restore_backup(legacy)
        rec=self.record('a1');sale=self.sale('s1')
        self.assertEqual(rec['status'],'domestic');self.assertNotIn('rate',rec);self.assertEqual(sale['status'],'complete')
    # ── 退役的 RYM 直达：历史绑定与令牌在启动迁移时清除，旧备份恢复时丢弃 ──
    def test_retired_rym_settings_removed(self):
        with self.store.connect() as db:
            db.execute("INSERT OR REPLACE INTO meta VALUES('rym-token',?)", ('"tok-123"',))
            db.execute("INSERT OR REPLACE INTO meta VALUES('rym-links',?)", ('{"A": "x"}',))
        self.store.migrate()
        b = self.store.backup()
        self.assertNotIn('rym-token', b['settings']); self.assertNotIn('rym-links', b['settings'])
        other = Store(Path(self.tmp.name) / 'other.sqlite3')
        other.restore_backup({**b, 'settings': {**b['settings'], 'rym-token': 'tok', 'rym-links': {'A': 'x'}}})
        with other.connect() as db:
            self.assertIsNone(db.execute("SELECT data FROM meta WHERE key IN ('rym-links','rym-token')").fetchone())

class RateServiceTests(unittest.TestCase):
    def test_weekend_rolls_back(self):
        svc=RateService(fetch=lambda s,e:{'2026-01-09':'4.429'})
        self.assertEqual(svc.get('2026-01-11'),'4.429')  # Sunday → Friday quote
    def test_unavailable_returns_none(self):
        from rates import RateUnavailable
        def boom(s,e):raise RateUnavailable('down')
        svc=RateService(fetch=boom)
        self.assertIsNone(svc.get('2026-01-09'))
    def test_cached_second_call_skips_fetch(self):
        calls=[]
        def fetch(s,e):
            calls.append(1);return {'2026-03-02':'4.5'}
        svc=RateService(fetch=fetch)
        self.assertEqual(svc.get('2026-03-02'),'4.5')
        self.assertEqual(svc.get('2026-03-02'),'4.5')
        self.assertEqual(len(calls),1)
    def test_state_after_edit_reuses_persisted_rates(self):
        with tempfile.TemporaryDirectory() as folder:
            path=Path(folder)/'rates.sqlite3'
            RateService(path,fetch=lambda s,e:{'2026-03-02':'4.5'}).warm(['2026-03-02'])
            def unexpected(s,e):
                self.fail('cached purchase dates must not fetch again')
            rates=RateService(path,fetch=unexpected)
            store=Store(Path(folder)/'albums.sqlite3',rates)
            rid=store.save({'title':'测试专辑','artist':'艺人','currency':'JPY',
                           'date':'2026-03-02','price':'2000','fees':'10'})['ids'][0]
            record=store.state()['records'][0]
            self.assertEqual(record['cost'],'100.00')
            store.save({**record,'note':'修改备注'})
            saved=store.state()['records'][0]
            self.assertEqual(saved['id'],rid)
            self.assertEqual(saved['note'],'修改备注')
            self.assertEqual(saved['cost'],'100.00')
    def test_warm_reuses_successful_weekend_and_holiday_lookup(self):
        calls=[]
        def fetch(s,e):
            calls.append((s,e));return {'2026-01-09':'4.429'}
        svc=RateService(fetch=fetch)
        dates=['2026-01-11','2026-01-12']
        for _ in range(3):
            svc.warm(dates)
            for d in dates:self.assertEqual(svc.get(d),'4.429')
        self.assertEqual(len(calls),1)
    def test_warm_fetches_new_date_instead_of_reusing_older_quote(self):
        calls=[]
        def fetch(s,e):
            calls.append((s,e));return {e:'4.6' if e=='2026-03-03' else '4.5'}
        svc=RateService(fetch=fetch)
        svc.warm(['2026-03-02'])
        svc.warm(['2026-03-02','2026-03-03'])
        self.assertEqual(svc.get('2026-03-02'),'4.5')
        self.assertEqual(svc.get('2026-03-03'),'4.6')
        self.assertEqual(len(calls),2)
    def test_warm_empty_result_keeps_missing_cost_without_repeated_fetch(self):
        calls=[]
        def fetch(s,e):calls.append((s,e));return {}
        with tempfile.TemporaryDirectory() as folder:
            svc=RateService(fetch=fetch)
            store=Store(Path(folder)/'albums.sqlite3',svc)
            store.save({'title':'测试专辑','artist':'艺人','currency':'JPY',
                        'date':'2026-03-02','price':'2000'})
            svc.warm(['2026-03-02'])
            for _ in range(2):self.assertIsNone(store.state()['records'][0]['cost'])
            self.assertEqual(len(calls),1)
    def test_failed_warm_retries_after_cooldown_without_repeating_per_date(self):
        from rates import RateUnavailable
        calls=[]
        def fetch(s,e):
            calls.append((s,e))
            if len(calls)==1:raise RateUnavailable('down')
            return {'2026-03-02':'4.5'}
        svc=RateService(fetch=fetch)
        with patch('rates.time',return_value=1000):
            svc.warm(['2026-03-02', '2026-03-03'])
            self.assertIsNone(svc.get('2026-03-02'))
            self.assertIsNone(svc.get('2026-03-03'))
            svc.warm(['2026-03-02', '2026-03-03'])
        self.assertEqual(len(calls),1)
        with patch('rates.time',return_value=1301):svc.warm(['2026-03-02'])
        self.assertEqual(svc.get('2026-03-02'),'4.5')
        self.assertEqual(len(calls),2)

    def test_failed_direct_lookup_has_cooldown_and_can_recover(self):
        from rates import RateUnavailable
        calls=[]
        def fetch(s,e):
            calls.append((s,e))
            if len(calls)==1:raise RateUnavailable('down')
            return {'2026-03-02':'4.5'}
        svc=RateService(fetch=fetch)
        with patch('rates.time',return_value=1000):
            self.assertIsNone(svc.get('2026-03-02'))
            self.assertIsNone(svc.get('2026-03-02'))
            svc.warm(['2026-03-02'])
        self.assertEqual(len(calls),1)
        with patch('rates.time',return_value=1301):
            self.assertEqual(svc.get('2026-03-02'),'4.5')
        self.assertEqual(len(calls),2)
    def test_warm_rechecks_today_when_quote_was_not_published(self):
        today=date.today().isoformat()
        yesterday=(date.today()-timedelta(days=1)).isoformat()
        calls=[]
        def fetch(s,e):
            calls.append((s,e))
            return {yesterday:'4.5'} if len(calls)==1 else {today:'4.6'}
        svc=RateService(fetch=fetch)
        with patch('rates.time',return_value=1000):
            svc.warm([today])
            self.assertEqual(svc.get(today),'4.5')
        with patch('rates.time',return_value=1299):svc.warm([today])
        self.assertEqual(len(calls),1)
        with patch('rates.time',return_value=1301):svc.warm([today])
        with patch('rates.time',return_value=1301):
            self.assertEqual(svc.get(today),'4.6')
        self.assertEqual(len(calls),2)
    def test_empty_lookup_can_retry_after_cooldown(self):
        calls=[]
        def fetch(s,e):
            calls.append((s,e));return {} if len(calls)==1 else {'2026-03-02':'4.5'}
        svc=RateService(fetch=fetch)
        with patch('rates.time',return_value=1000):
            svc.warm(['2026-03-02'])
            self.assertIsNone(svc.get('2026-03-02'))
        with patch('rates.time',return_value=1301):svc.warm(['2026-03-02'])
        self.assertEqual(svc.get('2026-03-02'),'4.5')
        self.assertEqual(len(calls),2)

if __name__=='__main__':unittest.main()
