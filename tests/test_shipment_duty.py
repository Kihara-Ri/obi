"""关税、混币与已入账运费的增减。使用固定样本，不连接外网。"""
import tempfile
import unittest
from decimal import Decimal
from pathlib import Path

from domain import ValidationError
from rates import RateService
from tools.seed_samples import seed, open_store


class DutyTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name) / 'samples'
        ids = seed(root)
        self.store = open_store(root)
        self.store.rates = RateService(fetch=lambda a, b: {b: '5.00'})
        self.ids = [ids[key] for key in ('spiderland', 'natsukusa', 'synchronicity')]
        self.before = self.fees()

    def fees(self):
        return {r['id']: Decimal(r['fees']) for r in self.store.state()['records'] if r['id'] in self.ids}

    def package(self):
        return next(s for s in self.store.backup()['shipments'] if s['id'] == self.sid)

    def create(self, **extra):
        data = dict(ids=self.ids[:2], method='EMS', date='2026-09-26', cost='2250',
                    currency='JPY', packing='100', duty='30.01')
        self.sid = self.store.ship({**data, **extra})['id']

    def check_total(self, expected):
        self.assertEqual(sum(self.fees().values()) - sum(self.before.values()), Decimal(expected))

    def test_membership_edit_and_cancel(self):
        self.create()
        self.check_total('147.51')
        self.assertEqual(self.package()['dutyCurrency'], 'CNY')
        self.store.update_shipment({'id': self.sid, 'add': self.ids[2:]})
        self.check_total('147.51')
        self.assertEqual(sum(Decimal(i['duty']) for i in self.package()['items']), Decimal('30.01'))
        self.store.update_shipment({'id': self.sid, 'remove': self.ids[:1], 'duty': '100', 'dutyCurrency': 'JPY'})
        self.check_total('122.50')
        self.assertEqual(self.fees()[self.ids[0]], self.before[self.ids[0]])
        self.store.restore_backup(self.store.backup())
        self.store.update_shipment({'id': self.sid, 'duty': '0', 'dutyCurrency': 'CNY'})
        self.check_total('117.50')
        self.store.update_shipment({'id': self.sid, 'duty': '12.01'})
        self.check_total('129.51')
        self.store.shipment_action({'id': self.sid, 'action': 'cancel'})
        self.assertEqual(self.fees(), self.before)

    def test_supplement_duty_without_repricing_yen(self):
        self.create()
        self.store.rates = RateService(fetch=lambda a, b: self.fail('人民币补税不重新取汇率'))
        self.store.update_shipment({'id': self.sid, 'cost': '2250', 'packing': '100',
                                    'currency': 'JPY', 'duty': '50.02', 'dutyCurrency': 'CNY'})
        self.check_total('167.52')

    def test_yen_only_on_duty(self):
        self.create(currency='CNY', cost='10.50', packing='0', duty='333', dutyCurrency='JPY', date='2099-01-01')
        self.assertTrue(self.package()['ratePending'])
        self.store.restore_backup(self.store.backup())
        self.store.update_shipment({'id': self.sid, 'date': '2026-09-26'})
        self.check_total('27.15')
        self.assertEqual(self.package()['dutyOriginal'], '333.00')
        for change in [{'packingCurrency': 'USD'}, {'duty': '-1'}, {'dutyCurrency': 'XXX'}]:
            with self.assertRaises(ValidationError):
                self.store.update_shipment({'id': self.sid, **change})
        self.check_total('27.15')
