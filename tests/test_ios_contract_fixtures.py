"""校验 iOS 契约样例的时效、拼装结果及真实增量分支。"""
import json
import subprocess
import sys
import unittest

from server.record_requirements import metadata_needs, purchase_needs
from server.sync_feed import TABLES
from tests.sync_feed_fixture import apply_changes
from tools.ios_contract_fixtures import (DETAIL_FIXTURE, ENTRY_FIXTURE, FIXTURE, FLOW_FIXTURE, GENERATOR,
                                         LISTING_EDIT_FIXTURE, ROOT, TRADE_FIXTURE)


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

    def test_listing_edit_preserves_order_and_checks_revision(self):
        case = json.loads(LISTING_EDIT_FIXTURE.read_bytes())
        before, after = case['before'], case['after']
        self.assertEqual(case['result'], {'count': 1})
        self.assertEqual(case['path'], '/api/listing/details')
        self.assertEqual(json.loads(case['bodyUTF8']), case['request'])
        self.assertTrue(before['listed'] and after['listed'])
        self.assertEqual(after['listingOrder'], before['listingOrder'])
        self.assertEqual(after['revision'], before['revision'] + 1)
        self.assertEqual(after['xianyuItemId'], '0000000000000001')
        self.assertEqual(case['stale'], {'error': '专辑的上架状态或资料已变更，请重新打开表单'})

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

    def test_trade_contract_actual_routes_and_state_transitions(self):
        fixture = json.loads(TRADE_FIXTURE.read_bytes())
        cases = {case['name']: case for case in fixture['cases']}
        app_cases = [case for case in cases.values() if case['source'] == 'app']
        self.assertEqual(len(app_cases), 21)
        for case in app_cases:
            with self.subTest(case=case['name']):
                self.assertEqual(case['result']['status'], 200)
                self.assertIsInstance(case['after']['items'][0]['net'], str)
                self.assertEqual(json.dumps(json.loads(case['request']), sort_keys=True,
                                            ensure_ascii=False, separators=(',', ':')), case['request'])
        self.assertEqual(cases['receive']['after']['receivedDate'], '2026-12-03')
        self.assertEqual(set(cases['receive']['copyStatuses'].values()), {'sold'})
        cancelled = cases['cancel']
        self.assertEqual(cancelled['after']['status'], 'cancelled')
        self.assertEqual(set(cancelled['copyStatuses'].values()), {'overseas'})
        bundle = cases['bundle-prices']['after']
        self.assertEqual([item['grossOriginal'] for item in bundle['items']], ['1100.00', '2050.00', '100.00'])
        self.assertEqual([item['packingOriginal'] for item in bundle['items']], ['43.00'] * 3)
        unshipped = cases['refund-unshipped']
        self.assertTrue(unshipped['after']['unshipped'])
        self.assertEqual(set(unshipped['copyStatuses'].values()), {'overseas'})
        self.assertEqual([unshipped['after'][k] for k in ('fees', 'postage', 'packing')], ['0.00'] * 3)
        self.assertEqual([cases['undo-unshipped']['after'][k] for k in ('fees', 'postage', 'packing')],
                         ['6.60', '7.70', '0.50'])
        self.assertEqual(set(cases['undo-unshipped']['copyStatuses'].values()), {'shipping'})
        returned = cases['returned-with-postage']
        self.assertEqual(set(returned['copyStatuses'].values()), {'domestic'})
        self.assertEqual(returned['after']['returnPostage'], '4.12')
        self.assertNotIn('returnPostage', cases['undo-returned']['after'])
        self.assertNotIn('returnPostage', cases['clear-return-postage']['after'])
        self.assertEqual(cases['return-postage']['after']['returnPostage'], '8.90')
        self.assertEqual(cases['private-delivery']['after']['reservation']['deposit'], '20.00')
        self.assertEqual(cases['agent-price-rejected']['result'], {
            'status': 400, 'body': {'error': '闲鱼同步的订单成交价以订单为准，不能修改'}})
        self.assertEqual(cases['agent-price-rejected']['before'], cases['agent-price-rejected']['after'])
        self.assertEqual(cases['agent-settled-date']['after']['status'], 'shipping')
        settled = cases['agent-buyer-received']['after']
        self.assertEqual((settled['status'], settled['receivedDate']), ('complete', '2026-12-11'))
        self.assertEqual(fixture['quote']['requestedDate'], '2026-12-04')

    def test_copy_detail_writes_follow_web_contract(self):
        fixture = json.loads(DETAIL_FIXTURE.read_bytes())
        cases = {case['name']: case for case in fixture['cases']}
        self.assertEqual(set(cases), {'metadata', 'photos', 'cover', 'correction', 'purchase',
                                      'favorite', 'unfavorite', 'stale-correction'})
        for name, case in cases.items():
            self.assertEqual(case['status'], 409 if name == 'stale-correction' else 200)
        meta = cases['metadata']
        self.assertEqual(set(json.loads(meta['bodyUTF8'])), {'id', 'revision', 'note', 'noteAlbum'})
        self.assertEqual(meta['before']['actual'], meta['after']['actual'])
        self.assertEqual(meta['before']['photoRevision'], meta['after']['photoRevision'])
        photos = cases['photos']
        self.assertEqual(photos['after']['photoRevision'], photos['before']['photoRevision'] + 1)
        self.assertEqual(photos['after']['photoCount'], 2)
        self.assertEqual(photos['after']['packaging']['photos'], {'disc': 0})
        self.assertTrue(cases['cover']['after']['cover'].startswith('/api/cover/'))
        correction = cases['correction']
        key = 'musicBrainzReleaseId'
        self.assertEqual(correction['before']['releaseInfo'][key], correction['after']['releaseInfo'][key])
        self.assertEqual(cases['purchase']['after']['actual'], '')
        self.assertEqual(cases['purchase']['after']['price'], '1150.00')
        self.assertTrue(fixture['favorites']['favorites'][correction['before']['id']])
        self.assertFalse(fixture['afterUnfavorite'])
        self.assertEqual(cases['stale-correction']['before'], cases['stale-correction']['after'])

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


class LookupContractFixtureTests(unittest.TestCase):
    def test_release_verification_preserves_copy_evidence(self):
        from tools.ios_contract_fixtures import LOOKUP_FIXTURE

        cases = {case['name']: case for case in json.loads(LOOKUP_FIXTURE.read_bytes())['cases']}
        self.assertEqual(set(cases), {'digital-reference', 'bind-physical', 'stale-physical', 'mark-handled'})
        for name, case in cases.items():
            with self.subTest(name=name):
                self.assertEqual(case['path'], '/api/records')
                request = json.loads(case['bodyUTF8'])
                self.assertEqual(set(request), {'id', 'revision', 'releaseInfo'})
                self.assertEqual(request['revision'], case['before']['revision'])
                self.assertEqual(case['status'], 400 if name == 'stale-physical' else 200)
                for key in ('title', 'artist', 'price', 'version', 'cover'):
                    self.assertEqual(case['after'].get(key), case['before'].get(key))
                for key in ('barcode', 'matrix', 'extras', 'observations', 'countryOverride'):
                    self.assertEqual(case['after']['releaseInfo'][key], case['before']['releaseInfo'][key])
        digital = cases['digital-reference']['after']['releaseInfo']
        self.assertEqual((digital['catalogKind'], digital['format'], digital['deezerId']), ('digital', 'CD', '42'))
        self.assertEqual(digital['catalogNumber'], '')
        physical = cases['bind-physical']['after']['releaseInfo']
        self.assertEqual((physical['discogsReleaseId'], physical['deezerId'], physical['pendingRelease']), ('42', '', ''))
        self.assertEqual(cases['stale-physical']['after'], cases['bind-physical']['after'])
        handled = cases['mark-handled']['after']['releaseInfo']
        self.assertEqual((handled['pendingRelease'], handled['manualRelease']), ('', '1'))


class IosReserveContractTests(unittest.TestCase):
    def test_reserve_contract_runs_production_routes(self):
        from tools.ios_contract_fixtures import RESERVE_FIXTURE

        fixture = json.loads(RESERVE_FIXTURE.read_bytes())
        cases = {step['name']: step for step in fixture['cases']}
        for action in ('new_order', 'add_items', 'save_item', 'found', 'unlink', 'delete_item',
                       'save_person', 'save_order', 'delete_order', 'delete_person'):
            with self.subTest(action=action):
                self.assertEqual(cases[action]['status'], 200)
                self.assertEqual(json.loads(cases[action]['request'])['action'], action)
        self.assertIsNone(json.loads(cases['found_without_copy']['request'])['recordId'])
        self.assertEqual(cases['stale']['status'], 409)
        self.assertEqual(cases['stale']['before'], cases['stale']['after'])
        for name in ('delete_locked_order', 'delete_locked_person'):
            self.assertEqual(cases[name]['status'], 400)
            self.assertEqual(cases[name]['before'], cases[name]['after'])
        delivery = cases['deliver']['after']['reservations-v1']['people'][0]['orders'][0]
        self.assertEqual(delivery['items'][0]['status'], 'delivered')
        self.assertEqual(delivery['items'][0]['deposit'], '21.50')
        self.assertEqual(delivery['deposit'], '10.00')
        self.assertEqual(delivery['depositSaleId'], delivery['items'][0]['saleId'])
        self.assertEqual(len(cases['discard_draft']['after']['purchase-drafts-v1']['drafts']), 1)
        self.assertEqual(cases['take_draft']['after']['purchase-drafts-v1']['drafts'], [])
        self.assertEqual(cases['take_draft']['after']['reservations-v1']['mine'][0]['recordId'],
                         cases['take_draft']['body']['ids'][0])
        self.assertEqual(cases['take_draft_twice']['status'], 409)

    def test_artist_mutations_use_idempotent_routes_and_reject_stale_associations(self):
        from tools.ios_contract_fixtures import ARTIST_FIXTURE

        fixture = json.loads(ARTIST_FIXTURE.read_bytes())
        cases = {case['name']: case for case in fixture['cases']}
        self.assertEqual({name for name, case in cases.items() if case['status'] == 409},
                         {'stale-bind', 'stale-link', 'stale-unlink'})
        self.assertIsNone(json.loads(cases['bind']['bodyUTF8'])['expectedArtistMbid'])
        self.assertEqual(cases['stale-bind']['binding']['artistMbid'], fixture['artistIDs'][1])
        self.assertIsNone(json.loads(cases['link']['bodyUTF8'])['expectedReleaseGroupMbid'])
        self.assertEqual(cases['stale-unlink']['link']['releaseGroupMbid'], fixture['workIDs'][1])
        self.assertIsNone(cases['unlink']['link'])
        self.assertEqual(cases['unlink']['result'], {'ok': True})
