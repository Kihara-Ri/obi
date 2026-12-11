"""校验 iOS 契约样例的时效、拼装结果及真实增量分支。"""
import json
import subprocess
import sys
import unittest

from server.record_requirements import metadata_needs, purchase_needs
from server.sync_feed import TABLES
from tests.sync_feed_fixture import apply_changes
from tools.ios_contract_fixtures import ENTRY_FIXTURE, FIXTURE, FLOW_FIXTURE, GENERATOR, ROOT


class IosContractFixtureTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fixture = json.loads(FIXTURE.read_bytes())

    def test_fixture_is_current(self):
        result = subprocess.run([sys.executable, GENERATOR, '--check'], cwd=ROOT,
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.fixture['generator'], GENERATOR)
        self.assertIn(str(FLOW_FIXTURE.relative_to(ROOT)), result.stdout)

    def test_flow_fixture_records_route_successes_and_rejections(self):
        flow = json.loads(FLOW_FIXTURE.read_bytes())
        cases = {case['name']: case for case in flow['cases']}
        self.assertEqual({name for name, case in cases.items() if case['status'] == 200}, {
            'create-jpy', 'create-cny', 'join', 'edit-date-jpy', 'edit-metadata', 'edit-add',
            'edit-remove', 'edit-combined', 'arrive', 'undo-arrive', 'cancel',
            'to-domestic', 'undo-to-domestic', 'to-overseas-one', 'undo-to-overseas-one',
            'to-overseas-many', 'undo-to-overseas-many', 'delete-one', 'delete-many', 'restore',
        })
        blocked = cases['undo-arrive-blocked']
        self.assertEqual(blocked['status'], 400)
        self.assertEqual(blocked['result'], {
            'error': '《The Glow Pt. 2》（售出中）不在国内库存，无法回滚；请先处理这些专辑',
        })
        stale = cases['undo-to-overseas-stale']
        self.assertEqual(stale['status'], 400)
        self.assertIn('无法撤销', stale['result']['error'])
        self.assertEqual(set(cases['edit-date-jpy']['request']), {'id', 'method', 'date', 'note'})
        self.assertEqual(set(cases['join']['request']), {'id', 'add'})
        self.assertEqual(flow['rate']['requestedDate'], '2026-09-26')

    def test_entry_fixture_checks_server_needs_at_the_write_boundary(self):
        cases = json.loads(ENTRY_FIXTURE.read_bytes())
        self.assertGreaterEqual(len(cases), 20)
        for case in cases:
            with self.subTest(case=case['name']):
                record = {**case['record'], 'obi': case['wireObi']}
                server = metadata_needs(record)
                if case.get('webStricter'):
                    self.assertLess(set(server), set(case['metadata']))
                else:
                    self.assertEqual(server, case['metadata'])
                self.assertEqual(purchase_needs(record), case['purchase'])

    def test_every_step_rebuilds_the_full_server_state(self):
        client = {table: [] for table in TABLES}
        for index, step in enumerate(self.fixture['steps']):
            with self.subTest(step=step['name']):
                changes = step['changes']
                self.assertEqual(changes['reset'], index == 0)
                self.assertEqual(set(changes['put']), set(TABLES))
                self.assertEqual(set(changes['drop']), set(TABLES))
                client = apply_changes(client, changes)
                self.assertEqual(client, step['expected'])

    def test_fixture_covers_each_ledger_change(self):
        steps = {step['name']: step for step in self.fixture['steps']}
        initial = steps['initial-reset']['expected']
        empty = {table: [] for table in TABLES}
        self.assertEqual(steps['initial-reset']['changes']['drop'], empty)

        edited, = steps['edit-note']['changes']['put']['records']
        before = next(row for row in initial['records'] if row['id'] == edited['id'])
        self.assertNotEqual(edited['note'], before['note'])
        self.assertEqual(edited['revision'], before['revision'] + 1)

        added, = steps['add-copy']['changes']['put']['records']
        self.assertNotIn(added['id'], [row['id'] for row in initial['records']])

        trashed = steps['trash-copy']['changes']
        trashed_copy, = trashed['put']['records']
        self.assertEqual(trashed_copy['status'], 'trash')
        self.assertEqual(trashed['drop'], empty)

        sold = steps['sell-copy']['changes']['put']
        sale, = sold['sales']
        sold_copy, = sold['records']
        item, = sale['items']
        self.assertEqual((sold_copy['status'], sold_copy['saleId'], item['recordId']),
                         ('shipping', sale['id'], sold_copy['id']))
        self.assertIsNone(sold_copy['cost'])
        self.assertIsNone(item['profit'])

        packed = steps['pack-shipment']['changes']
        shipment, = packed['put']['shipments']
        self.assertEqual(shipment['batch'], '261002')
        copies = packed['put']['records']
        self.assertEqual({row['id'] for row in copies}, {item['recordId'] for item in shipment['items']})
        self.assertEqual({(row['status'], row['shipmentId']) for row in copies}, {('transit', shipment['id'])})
        self.assertEqual({row['label'] for row in copies}, {'261002-01', '261002-02'})

        settings = steps['settings-only']['changes']
        self.assertEqual((settings['put'], settings['drop']), (empty, empty))
        self.assertNotIn('order', settings)
        self.assertEqual(settings['cursor'], packed['cursor'])
        self.assertTrue(packed['modules']['enabled']['showcase'])
        self.assertFalse(settings['modules']['enabled']['showcase'])

        reordered = steps['reorder-copies']['changes']
        self.assertEqual((reordered['put'], reordered['drop']), (empty, empty))
        self.assertNotEqual(reordered['cursor'], settings['cursor'])
        self.assertNotEqual(reordered['order']['records'], [row['id'] for row in steps['settings-only']['expected']['records']])

        restored = steps['restore-drop']
        self.assertEqual(restored['changes']['drop'], {'records': [added['id']], 'sales': [sale['id']],
                                                       'shipments': [shipment['id']]})
        self.assertEqual(restored['expected'], initial)
