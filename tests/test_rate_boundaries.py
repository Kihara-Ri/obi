"""Fixed samples prove read/prepare/write separation and date revaluation."""
import tempfile
import unittest
from pathlib import Path
from decimal import Decimal
from domain import ValidationError
from rates import RateService
from tools.seed_samples import seed, open_store


class RateBoundaryTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup)
        self.ids=seed(Path(self.tmp.name)/'samples');self.store=open_store(Path(self.tmp.name)/'samples')

    def test_state_is_cache_only_and_unknown_price_does_not_request_quotes(self):
        self.store.rates=RateService(fetch=lambda s,e:self.fail('state must not fetch'))
        state=self.store.state()
        self.assertTrue(any(r['cost'] is None for r in state['records']))
        unknown={r['date'] for r in state['records'] if r['price']==''}
        requested=set(state['rateService']['neededDates'])
        wanted={r['date'] for r in state['records'] if r['currency']=='JPY' and r['price']!='' and r['actual']==''}
        self.assertEqual(requested,wanted)

    def transit(self):
        # 样本库有在途与已签收两条包裹；汇率边界只针对在途的 JPY 包裹
        return next(s for s in self.store.backup()['shipments'] if s['status']=='transit')

    def test_future_shipment_waits_for_exact_rate_and_books_once(self):
        from datetime import date, timedelta
        from unittest.mock import patch
        from threading import Lock
        from financial_rates import settle
        today = date.today()
        when = today.isoformat()
        yesterday = (today - timedelta(days=1)).isoformat()
        rid = self.ids['spiderland']
        clock = [1000]
        rates = self.store.rates = RateService(fetch=lambda a,b:{yesterday:'4'}, now=lambda:clock[0])
        def record():
            return next(r for r in self.store.state()['records'] if r['id']==rid)
        fees = Decimal(record()['fees'])
        with patch('financial_rates.date', wraps=date) as calendar:
            calendar.today.return_value = today - timedelta(days=1)
            sid = self.store.ship({'ids':[rid], 'method':'EMS', 'cost':'2250', 'packing':'100',
                                   'currency':'JPY','date':when})['id']
        def package():
            return next(s for s in self.store.state()['shipments'] if s['id']==sid)
        self.store.restore_backup(self.store.backup())
        self.assertIsNone(record()['cost'])
        self.assertEqual(package()['costOriginal'],'2250.00')
        self.assertIsNone(package()['items'][0]['fee'])
        lock = Lock()
        settle(self.store,lock)
        self.assertIsNone(package()['cost'])
        self.assertEqual(Decimal(record()['fees']),fees)
        clock[0]+=301
        rates.fetch=lambda a,b:{when:'5'}
        settle(self.store,lock)
        settle(self.store,lock)
        self.assertEqual(package()['cost'],'112.50')
        self.assertEqual(package()['rateQuote']['quoteDate'],when)
        self.assertEqual(Decimal(record()['fees']),fees+Decimal('117.50'))
        self.assertNotIn('ratePending',package())

    def test_pending_shipment_still_shows_purchase_cost_without_freight(self):
        rates = self.store.rates = RateService(fetch=lambda a,b:{'2026-08-07':'4'})
        rates.warm({'2026-08-08'})
        rid = self.ids['spiderland']
        def record():
            return next(r for r in self.store.state()['records'] if r['id']==rid)
        booked = record()['cost']
        self.assertIsNotNone(booked)
        self.assertNotIn('buyCost',record())
        sid = self.store.ship({'ids':[rid], 'method':'EMS', 'cost':'2250', 'currency':'JPY', 'date':'2099-01-01'})['id']
        self.assertIsNone(record()['cost'])
        self.assertEqual(record()['buyCost'], booked)
        self.store.shipment_action({'id':sid,'action':'cancel'})
        self.assertNotIn('buyCost',record())

    def test_future_edit_reverses_booking_and_allows_membership_and_cancel(self):
        s=self.transit()
        sid=s['id']
        self.store.update_shipment({'id':sid,'date':'2099-01-01'})
        self.store.update_shipment({'id':sid,'add':[self.ids['spiderland']]})
        after=self.transit()
        self.assertNotIn('rateQuote',after)
        self.assertIsNone(after['cost'])
        self.assertEqual(sum(Decimal(i['feeOriginal']) for i in after['items']),Decimal(s['costOriginal']))
        self.store.shipment_action({'id':sid,'action':'cancel'})
        self.assertFalse(any(r.get('shipmentId')==sid for r in self.store.state()['records']))
        with self.assertRaisesRegex(ValidationError,'未来'):
            self.store.prepare_financial('sell',{'date':'2099-01-01','currency':'JPY','gross':'100'})

    def test_non_trading_day_waits_until_previous_rate_is_confirmed(self):
        from financial_rates import ready
        rates=RateService(today=lambda:'2025-01-05',fetch=lambda a,b:{'2025-01-03':'4.8'})
        when='2025-01-05'
        self.assertFalse(ready(rates.resolve(when),when))
        rates.today=lambda:'2025-01-08'
        confirmed=rates.resolve(when)
        self.assertTrue(ready(confirmed,when))
        self.assertEqual(confirmed['quoteDate'],'2025-01-03')

    def test_date_only_edit_revalues_and_prepared_snapshot_rejects_concurrent_edit(self):
        shipment=self.transit()
        self.store.rates=RateService(fetch=lambda s,e:{e:'5.0'})
        payload={'id':shipment['id'],'date':'2026-08-21'}
        prepared=self.store.prepare_financial('update_shipment',payload)
        self.store.update_shipment(payload,prepared=prepared)
        after=self.transit()
        self.assertEqual(after['cost'],'112.45')
        self.assertEqual(after['rateQuote']['quoteDate'],'2026-08-21')
        self.assertEqual(sum(Decimal(i['fee']) for i in after['items']),Decimal('112.45'))
        with self.assertRaisesRegex(ValidationError,'变更'):
            self.store.update_shipment(payload,prepared=prepared)

    def test_prepared_write_cannot_fetch_and_membership_keeps_total(self):
        shipment=self.transit()
        self.store.rates=RateService(fetch=lambda s,e:{e:'5.0'})
        payload={'id':shipment['id'],'cost':'1000','currency':'JPY'}
        prepared=self.store.prepare_financial('update_shipment',payload)
        self.store.rates.fetch=lambda s,e:self.fail('commit must not fetch')
        self.store.update_shipment(payload,prepared=prepared)
        before=self.transit()
        self.store.update_shipment({'id':shipment['id'],'add':[self.ids['spiderland']]})
        after=self.transit()
        self.assertEqual(before['cost'],after['cost'])
        self.assertEqual(before['rateQuote'],after['rateQuote'])

    def test_prepared_quote_expiring_before_commit_is_rejected_without_network(self):
        shipment=self.transit()
        from datetime import date
        clock=[1000]
        self.store.rates=RateService(fetch=lambda s,e:{e:'5.0'},now=lambda:clock[0])
        payload={'id':shipment['id'],'date':date.today().isoformat()}
        prepared=self.store.prepare_financial('update_shipment',payload)
        self.store.rates.fetch=lambda s,e:self.fail('must not refresh under commit lock')
        clock[0]=1301
        with self.assertRaisesRegex(ValidationError,'过期'):
            self.store.update_shipment(payload,prepared=prepared)
        self.assertEqual(self.transit(),shipment)

    def test_financial_http_route_prepares_outside_global_write_lock(self):
        from types import SimpleNamespace
        from server import write_control
        from server.handlers import http_ledger, http_system
        def fetch(start, end):
            self.assertFalse(write_control.WRITE_LOCK.locked())
            return {end: '4.7'}
        self.store.rates = RateService(fetch=fetch)
        replies = []
        handler = SimpleNamespace(send=lambda body: replies.append(body))
        http_ledger.api_shipments(handler, SimpleNamespace(store=self.store),
                             {'ids': [self.ids['spiderland']], 'method': 'EMS', 'currency': 'JPY',
                              'cost': '1000', 'date': '2026-10-01'})
        self.assertIn('id', replies[0])

    def test_cold_csv_export_does_not_fetch(self):
        from types import SimpleNamespace
        from server import write_control
        from server.handlers import http_ledger, http_system
        self.store.rates = RateService(fetch=lambda s,e:self.fail('CSV must not fetch'))
        replies = []
        handler = SimpleNamespace(path='/api/export', send=lambda body, **kwargs: replies.append(body))
        http_system.api_export(handler, SimpleNamespace(store=self.store))
        self.assertIn('The Dark Side of the Moon', replies[0].decode() if isinstance(replies[0], bytes) else replies[0])
