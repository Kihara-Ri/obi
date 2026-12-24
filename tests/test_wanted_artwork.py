"""Real HTTP and MCP entry points, isolated sample data and mocked public providers."""
from unittest.mock import Mock, patch
from test_wanted_parity import WantedFixture, ALBUM
from tools.seed_samples import wanted_group
from server.reservations.wanted_edits import BASE
from server.reservations.wanted_artwork import enrich

GID = wanted_group()['id']
BASE_URL = 'https://coverartarchive.org/release/' + GID
URL = BASE_URL + '/front-500'
PICK = dict(ALBUM, source='discogs', albumId='discogs-m12', year='2010')
MATCH = dict(ALBUM, year='2010', exact=True, provider='MusicBrainz / Cover Art Archive',
             thumbnail=BASE_URL + '/1234-500.jpg')


class Artwork(WantedFixture):
    def setUp(self):
        super().setUp()
        self.svc.covers = Mock()
        self.svc.cover_store = Mock()
        self.svc.covers.search.return_value = dict(candidates=[MATCH])

    def ref(self):
        hit = dict(PICK, id=PICK['albumId'])
        with patch('server.reservations.wanted_catalog.query', return_value=dict(albums=[hit], sources={})):
            return self.call('search_albums', text=ALBUM['title'])['candidates'][0]['candidate']

    def add(self):
        plan = self.call('prepare_wanted', revision=0, candidates=[self.ref()], target={'kind':'mine'})
        result = self.call('add_wanted', plan=plan['plan'])
        self.assertEqual(result['added'], self.call('add_wanted', plan=plan['plan'])['added'])
        return result

    def test_same_art_and_business_fields(self):
        result = self.add()
        self.assertEqual(result['missingCovers'], [])
        mcp, = self.doc()['mine']
        self.assertEqual(mcp['cover'], URL)
        self.svc.cover_store.enqueue.assert_called_with(URL)
        self.web('reservations', action='new_order', customer={'name':'样本客户'}, order={},
                 items=[PICK], expectedRevision=1)
        manual, = self.doc()['people'][0]['orders'][0]['items']
        mcp.pop('via')
        self.assertEqual(dict(mcp, id=manual['id']), manual)

    def test_repair_only_hole(self):
        self.svc.cover_store.get.return_value = None
        result = self.add()
        row, = result['added']
        self.assertEqual(result['missingCovers'], [row['id']])
        self.svc.cover_store.get.return_value = True
        expected = {k: dict(row, personId=row['owner']['personId'])[k] for k in BASE}
        req = dict(expected=expected, candidate=self.ref())
        repair = 'repair_wanted_metadata'
        plan = self.call(repair, revision=1, items=[req])
        self.assertEqual(plan['changes'][0]['after'], {'cover': URL})
        self.assertFalse(self.doc()['mine'][0].get('cover'))
        self.call(repair, plan=plan['plan'])
        self.assertEqual(self.call('list_wanted')['items'], [dict(row, cover=URL)])
        self.assertEqual(self.call(repair, revision=2, items=[req])['changes'][0]['after'], {})

    def test_reject_mismatches_and_preserve(self):
        self.svc.covers.search.return_value = dict(candidates=[
            dict(MATCH, exact=False), dict(MATCH, year='2011'), dict(MATCH, artist='Other'),
            dict(MATCH, title=MATCH['title']+' Live'), dict(MATCH, thumbnail='https://example.org/bad')])
        item = dict(PICK)
        enrich(self.svc, [item])
        self.assertEqual(item, PICK)
        self.svc.cover_store.get.assert_not_called()
        self.svc.covers.search.reset_mock()
        enrich(self.svc, [dict(PICK, cover=URL)])
        self.svc.covers.search.assert_not_called()

    def test_existing_catalogue_without_reselection(self):
        self.svc.covers.search.return_value = dict(candidates=[])
        row, = self.add()['added']
        self.svc.covers.search.return_value = dict(candidates=[MATCH])
        expected = {k: dict(row, personId=row['owner']['personId'])[k] for k in BASE}
        req = dict(expected=expected, coverOnly=True)
        tool = 'repair_wanted_metadata'
        self.call(tool, 'invalid_argument', revision=1, items=[dict(req, clear=['note'])])
        plan = self.call(tool, revision=1, items=[req])
        self.assertEqual(plan['changes'][0]['after'], dict(cover=URL))
        self.call(tool, plan=plan['plan'])
        self.assertEqual(self.call('list_wanted')['items'], [dict(row, cover=URL)])
        again = self.call(tool, revision=2, items=[req])
        self.assertEqual(again['changes'][0]['after'], {})

    def test_timeout(self):
        from threading import Event
        gate = Event()
        self.svc.covers.search.side_effect = lambda *_: (gate.wait(2), dict(candidates=[MATCH]))[1]
        item = dict(PICK)
        try: enrich(self.svc, [item], timeout=0)
        finally: gate.set()
        self.assertNotIn('cover', item)

    def select(self, row, **overrides):
        art = dict(MATCH, token='sample', **overrides)
        self.svc.covers.search.return_value = dict(candidates=[art])
        hit, = self.call('search_covers', **ALBUM, country='JP')['candidates']
        self.svc.covers.search.assert_called_with(ALBUM['title'], ALBUM['artist'], 'JP')
        expected = {k: dict(row, personId=row['owner']['personId'])[k] for k in (*BASE, 'cover')}
        return dict(expected=expected, coverCandidate=hit['coverCandidate'], coverEvidence='已对照样本原图及封面标题')

    def test_agent_follow_up(self):
        self.svc.covers.search.return_value = dict(candidates=[])
        result = self.add()
        row, = result['added']
        task, = result['coverFollowUp']['items']
        self.assertEqual((task['id'], task['reason']), (row['id'], 'missing'))
        self.assertIn('search_covers', result['coverFollowUp']['instructions'])
        repair = 'repair_wanted_metadata'
        req = self.select(row, year='2012')
        plan = self.call(repair, revision=1, items=[req])
        diff, = plan['changes']
        self.assertEqual(diff['after'], {'cover': URL})
        self.assertEqual(diff['coverProof']['year'], '2012')
        self.assertEqual(diff['coverProof']['evidence'], req['coverEvidence'])
        self.assertEqual(self.call('list_wanted')['items'], [row])
        self.call(repair, plan=plan['plan'])
        self.assertEqual(self.call('list_wanted')['items'], [dict(row, cover=URL)])
        req['expected']['cover'] = URL
        self.call(repair, 'invalid_argument', revision=2, items=[req])

    def test_untrusted_or_wrong_art(self):
        self.svc.covers.search.return_value = dict(candidates=[])
        row, = self.add()['added']
        def reject(req):
            self.call('repair_wanted_metadata', 'invalid_argument', revision=1, items=[req])
        for change in [dict(artist='Other'), dict(title=MATCH['title'] + ' Live'),
                       dict(exact=False), dict(thumbnail='https://example.org/bad')]:
            reject(self.select(row, **change))
        req = self.select(row)
        reject(dict(req, clear=['note']))
        reject(dict(req, coverEvidence=' '))
        reject(dict(req, coverCandidate=URL))
        self.svc.cover_store.get.return_value = None
        reject(req)
        self.assertEqual(self.doc()['revision'], 1)

    def test_group_front_404_and_transient(self):
        cache = self.svc.cover_store
        cache.get.return_value = None
        result = self.call('add_wanted', plan=self.plan())
        row, = result['added']
        self.assertTrue(row['cover'])
        self.assertEqual(result['coverFollowUp']['items'][0]['reason'], 'not_found')
        req = self.select(row)
        cache.get.side_effect = OSError('offline')
        self.call('repair_wanted_metadata', 'invalid_argument', revision=1, items=[req])
        cache.get.side_effect = lambda url: None if url == row['cover'] else True
        plan = self.call('repair_wanted_metadata', revision=1, items=[req])
        self.call('repair_wanted_metadata', plan=plan['plan'])
        self.assertEqual(self.call('list_wanted')['items'], [dict(row, cover=URL)])
