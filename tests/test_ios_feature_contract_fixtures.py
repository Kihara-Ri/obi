"""验证查询、客户委托和艺人关联的 iOS 契约。"""
import json
import unittest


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


class ArtistContractFixtureTests(unittest.TestCase):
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
