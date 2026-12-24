"""生成副本详情修改与发行版核对样例。"""
import base64
import json
from uuid import UUID

from server import Services, idempotency, routes
from server.handlers import http_ledger
from tools import seed_samples
from tools.ios_fixture_support import Response


def build_detail(data_dir):
    """以固定库存副本经过生产写路由，冻结与 Swift 比较的精确正文。"""
    rid = seed_samples.seed_listing_photos(data_dir, copy_key='wywh')['wywh']
    store = seed_samples.open_store(data_dir)
    svc = Services(store=store, rates=store.rates)
    lookup = lambda: next(row for row in store.backup()['records'] if row['id'] == rid)
    base = lookup()
    info = dict(base['releaseInfo'], musicBrainzReleaseId='00000000-0000-4000-8000-000000000042')
    store.save({'id': rid, 'revision': base['revision'], 'releaseInfo': info, 'actual': '20.00',
                'packaging': {'structure': 'jewel', 'photos': {'front': 0, 'disc': 1}}})
    cases = []

    def post(name, path, fields, *, identify=True, expected=200):
        record = lookup()
        body = {'id': rid, 'revision': record['revision'], **fields} if identify else fields
        raw = json.dumps(body, ensure_ascii=False, sort_keys=True, separators=(',', ':')).replace('/', r'\/').encode()
        h = Response(str(UUID(int=len(cases) + 1, version=4)))
        fn, access, locked = routes.resolve_post(path)
        assert access is True
        idempotency.dispatch(h, svc, path, raw, json.loads(raw), fn, locked, session_json=True)
        assert h.status == expected, (name, h.status, h.body)
        cases.append(dict(name=name, path=path, bodyUTF8=raw.decode(), status=h.status,
                          before=record, after=lookup()))

    metadata = '/api/records/metadata'
    post('metadata', metadata, {'note': '示例副本备注', 'noteAlbum': '示例共享备注'})
    token = '23' * 16
    photo = store.photos_dir / rid / '0.png'
    upload = Response(path='/api/photos/stage?token=' + token)
    http_ledger.api_stage_photo(upload, svc, photo)
    cover_data = base64.b64encode(photo.read_bytes()).decode()
    post('photos', metadata, {'photos': [1, {'upload': upload.body['ref']}],
                              'packaging': {'structure': 'jewel', 'photos': {'disc': 0}, 'photoRegions': {}}})
    post('cover', metadata, {**store.stash_cover({'cover': 'data:image/png;base64,' + cover_data}),
                             'coverSource': {'title': '', 'artist': '', 'provider': 'upload'}})
    post('correction', '/api/records/correction', {'title': 'Wish You Were Here (Demo)', 'catalogNumber': 'TOCP-0002'})
    post('purchase', '/api/records', dict(price='1150', currency='JPY', date='2026-09-26', fees='10.20',
                                         location='示例唱片行', buyPostage='180', coupon='100', actual=''))
    post('favorite', '/api/album-favorites', {'recordId': rid, 'liked': True}, identify=False)
    favored = store.album_favorites()
    post('unfavorite', '/api/album-favorites', {'recordId': rid, 'liked': False}, identify=False)
    post('stale-correction', '/api/records/correction', {'title': '过期编辑', 'revision': 1}, expected=409)
    return {'cases': cases, 'favorites': favored, 'afterUnfavorite': store.album_favorites()['favorites']}


def build_lookup_verification(data_dir):
    """按网页核对正文走生产记录写路由，只替换公开目录的外部访问。"""
    from types import SimpleNamespace

    ids = seed_samples.seed(data_dir)
    store = seed_samples.open_store(data_dir)
    path = '/api/records'
    handler, access, locked = routes.resolve_post(path)
    assert access is True
    cases, published = [], {}
    svc = Services(store=store, rates=store.rates,
                   releases=SimpleNamespace(release_details=lambda ident: published[ident]))

    def read(rid):
        return next(r for r in store.backup()['records'] if r['id'] == rid)

    rid = ids['wywh']
    row = read(rid)
    store.save(dict(id=rid, revision=row['revision'], releaseInfo=dict(row['releaseInfo'],
        pendingRelease='1', matrix='示例 M-01', extras='示例歌词册', observations='示例侧标照片', countryOverride='JP')))

    def send(name, before, info, *, candidate=None, medium='auto', expected=200):
        body = dict(id=before['id'], revision=before['revision'], releaseInfo=info)
        raw = json.dumps(body, ensure_ascii=False, sort_keys=True, separators=(',', ':')).replace('/', r'\/').encode()
        key = str(UUID(int=len(cases) + 1, version=4))
        response = Response(key, path)
        idempotency.dispatch(response, svc, path, raw, json.loads(raw), handler, locked, session_json=True)
        assert response.status == expected, (name, response.status, response.body)
        if expected == 200:
            replay = Response(key, path)
            idempotency.dispatch(replay, svc, path, raw, json.loads(raw), handler, locked, session_json=True)
            assert replay.options['headers']['Idempotent-Replay'] == 'true'
        cases.append(dict(name=name, path=path, bodyUTF8=raw.decode(), status=response.status, candidate=candidate,
                          medium=medium, before=before, after=read(before['id']), result=response.body))

    def bind(name, ident, identity_key, release, medium='auto', digital=False):
        before = read(rid)
        old = before['releaseInfo']
        candidate = dict(id=ident, title=before['title'], artist=before['artist'], releaseInfo=release)
        published[ident] = dict(release, barcodes=[old['barcode']])
        ident_fields = dict.fromkeys(('musicBrainzReleaseId', 'discogsReleaseId', 'deezerId', 'itunesId',
                                     'ndlBibId', 'manualRelease', 'regionCandidates', 'alternateReleaseIds',
                                     'barcodeConfirmedByUser', 'pendingRelease'), '')
        ident_fields[identity_key] = ident.split('-', 1)[1]
        next_info = dict(release, **ident_fields)
        if digital:
            next_info.update(dict.fromkeys(('country', 'releaseDate', 'label', 'catalogNumber',
                                            'packaging', 'discCount', 'edition'), ''))
            next_info.update(catalogKind='digital', format='CD')
        next_info.update({key: old[key] for key in ('barcode', 'matrix', 'extras', 'observations', 'countryOverride')})
        send(name, before, next_info, candidate=candidate, medium=medium)
        return before, next_info

    bind('digital-reference', 'deezer-42', 'deezerId', dict(format='Digital Media', country='US',
        releaseDate='2026-01-02', label='示例厂牌', catalogNumber='数字版号', tracklist=['1-01 Shine On']),
        medium='cd', digital=True)
    before, saved = bind('bind-physical', 'discogs-42', 'discogsReleaseId',
                         dict(format='CD', country='US', barcode=seed_samples.ean13('200100000010'),
                              catalogNumber='TOCP-0002', tracklist=['1-01 Shine On']))
    send('stale-physical', before, saved, candidate=cases[-1]['candidate'], expected=400)

    handled = read(ids['dsotm-jp'])
    send('mark-handled', handled, dict(handled['releaseInfo'], pendingRelease='', manualRelease='1'))
    return {'cases': cases}
