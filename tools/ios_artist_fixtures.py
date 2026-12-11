"""生成库内艺人核对与作品关联样例。"""
import json
from uuid import UUID

from server import Services, idempotency, routes
from tools import seed_samples
from tools.ios_fixture_support import GENERATOR, Response


def build_artist(data_dir):
    """在固定样本库走真实路由与幂等分发，只替换 MusicBrainz 来源。"""
    from server.artists import ArtistService

    ids = seed_samples.seed(data_dir)
    store = seed_samples.open_store(data_dir)
    svc = Services(store=store)
    record = next(row for row in store.backup()['records'] if row['id'] == ids['wywh'])
    name = record['artist']
    artist_ids = [str(UUID(int=n, version=4)) for n in (501, 502)]
    work_ids = [str(UUID(int=n, version=4)) for n in (503, 504)]
    first, second = artist_ids
    work, other = work_ids

    class Source:
        def get(self, path, _params):
            kind, mbid = path.split('/')
            if kind == 'artist' and mbid in artist_ids:
                return {'id': mbid, 'name': name}
            if kind == 'release-group' and mbid in work_ids:
                return {'id': mbid, 'artist-credit': [{'artist': {'id': second}}]}
            raise AssertionError(path)

    svc.artists = ArtistService(store, Source(), None)
    cases = []

    def post(case, action, body, expected=200):
        path = '/api/artists/' + action
        raw = json.dumps(body, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode()
        key = str(UUID(int=600 + len(cases), version=4))
        handler, access, locked = routes.resolve_post(path)
        assert access is True
        response = Response(key, path)
        idempotency.dispatch(response, svc, path, raw, body, handler, locked, session_json=True)
        assert response.status == expected, (case, response.status, response.body)
        if expected == 200:
            replay = Response(key, path)
            idempotency.dispatch(replay, svc, path, raw, body, handler, locked, session_json=True)
            assert replay.status == 200 and replay.body == response.body
            assert replay.options['headers']['Idempotent-Replay'] == 'true'
        cases.append(dict(name=case, path=path, bodyUTF8=raw.decode(), status=response.status,
                          result=response.body, binding=store.artist_identities().get(name),
                          link=store.record_work_links().get(record['id'])))

    post('bind', 'bind', dict(artist=name, artistMbid=first, expectedArtistMbid=None))
    post('rebind', 'bind', dict(artist=name, artistMbid=second, expectedArtistMbid=first))
    post('stale-bind', 'bind', dict(artist=name, artistMbid=first, expectedArtistMbid=None), 409)
    copy = dict(artist=name, recordArtist=name, recordId=record['id'], recordTitle=record['title'])
    post('link', 'work-link', dict(copy, releaseGroupMbid=work, expectedReleaseGroupMbid=None))
    post('relink', 'work-link', dict(copy, releaseGroupMbid=other, expectedReleaseGroupMbid=work))
    post('stale-link', 'work-link', dict(copy, releaseGroupMbid=work, expectedReleaseGroupMbid=None), 409)
    post('stale-unlink', 'work-unlink', dict(recordId=record['id'], expectedReleaseGroupMbid=work), 409)
    post('unlink', 'work-unlink', dict(recordId=record['id'], expectedReleaseGroupMbid=other))
    return {'generator': GENERATOR, 'record': record, 'artistIDs': artist_ids, 'workIDs': work_ids, 'cases': cases}
