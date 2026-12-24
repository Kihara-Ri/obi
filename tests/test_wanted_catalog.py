"""Exercise cached artist pagination, fallback, ambiguous titles, atomicity and consent."""
from unittest.mock import patch
from test_wanted_parity import WantedFixture, ALBUM
from tools.seed_samples import wanted_group
from server.auth import agent_clients


class Catalog(WantedFixture):
    def test_shared_artist_and_details(self):
        mbid = wanted_group(2)['id']
        second = dict(ALBUM, title=wanted_group(1)['title'] + ' 2')
        def fetch(path, params):
            if path == 'artist':
                return {'artists': [dict(id=mbid, name=ALBUM['artist'])]}
            index = params['offset']
            group = dict(wanted_group(index), title=[ALBUM, second][index]['title'])
            group['artist-credit'][0]['artist'] = {'id': mbid}
            return {'release-group-count': 2, 'release-groups': [group]}
        with patch.object(self.svc.artists.mb, 'get', side_effect=fetch) as get:
            for _ in range(2):
                rows = self.call('resolve_albums', items=[ALBUM, second])['results']
                self.assertEqual([r['status'] for r in rows], ['matched', 'matched'])
                self.assertFalse(any('choiceRequest' in r for r in rows))
            self.assertEqual(get.call_count, 3)
        self.svc.releases._mb_json.assert_not_called()
        with patch('server.catalog.album_about.album_about', return_value={'complete': True}), \
                patch('server.catalog.text_search.group_versions', return_value=[{'id': 'version'}]):
            detail = self.call('get_album_details', candidate=rows[0]['candidate'])
            self.assertEqual(detail['versions']['candidates'][0]['id'], 'version')
            self.assertEqual(detail['album']['albumId'], wanted_group()['id'])
        refs = [r['candidate'] for r in rows]
        self.call('prepare_wanted', 'needs_choice', revision=0, candidates=refs)
        self.call('prepare_wanted', 'invalid_argument', revision=0, target={'kind': 'mine'}, candidates=refs + ['x'])
        self.assertEqual(self.doc()['revision'], 0)
        plan = self.call('prepare_wanted', revision=0, target={'kind': 'mine'}, candidates=refs)
        self.assertEqual(len(self.call('add_wanted', plan=plan['plan'])['added']), 2)
        self.assertEqual(self.doc()['revision'], 1)

    def test_discogs_missing_art_and_preferences(self):
        from unittest.mock import Mock
        self.svc.releases._mb_json.return_value = {'release-groups': []}
        self.svc.releases.discogs = Mock()
        self.svc.releases.discogs._get.return_value = {'results': [dict(id=42, title='{artist} - {title}'.format(**ALBUM))]}
        self.svc.wanted_review_all = True
        row = self.call('resolve_albums', items=[ALBUM])['results'][0]
        self.assertEqual(row['status'], 'ambiguous')
        ref = row['candidates'][0]['candidate']
        self.assertEqual(self.call('list_wanted_targets')['preferences']['match'], 'ask')
        card = self.call('show_choices', **row['choiceRequest'])
        self.assertEqual(card['options'][0]['candidate'], ref)
        self.assertEqual(card['options'][0]['label'], ALBUM['title'])
        self.assertEqual(card['options'][-1]['action'], 'keep_searching')
        self.assertNotIn('版', card['question'])
        self.call('show_choices', 'invalid_argument', albums=[ref], options=[{'label':'日版'}])
        self.call('show_choices', 'invalid_argument', albums=['unknown'])
        plan = self.call('prepare_wanted', revision=0, target={'kind': 'mine'}, candidates=[ref])
        item = self.call('add_wanted', plan=plan['plan'])['added'][0]
        self.assertEqual((item['source'], item['albumId'], item['cover']), ('discogs', 'discogs-m42', None))

    def test_revoked_edit_and_wrong_owner(self):
        row = self.call('add_wanted', plan=self.plan())['added'][0]
        expected = {k: row[k] for k in ('id', 'artist', 'title', 'note', 'requirement', 'orderId')}
        args = dict(revision=1, expected=dict(expected, personId='me'), changes={'note': '用户要求'})
        self.call('edit_wanted', 'invalid_argument', **dict(args, changes={'deposit': '1'}))
        ref = self.call('edit_wanted', **args)['confirmationUrl'].split('=')[1]
        path = '/api/oauth/wanted-edit'
        self.assertEqual(self.http(path, dict(request=ref), origin=self.origin)[0], 401)
        agent_clients.set_scopes(self.root, '样本', ['reserve:read'])
        self.assertEqual(self.http(path, dict(request=ref), origin=self.origin, cookie=self.cookie)[0], 400)
        self.assertEqual(self.doc()['revision'], 1)
