#!/usr/bin/env python3
"""生成 iOS 增量同步、录入、交易与流转契约。"""
import argparse
import base64
import json
import sys
from datetime import datetime, timezone
from functools import partial
from itertools import count
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from uuid import UUID

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from server import Services, idempotency, routes, state_sync, sync_feed  # noqa: E402
from tools.ios_entry_fixtures import build_record_needs  # noqa: E402
from tools.ios_trade_fixtures import build_trades  # noqa: E402
from tools.ios_flow_fixtures import Response, build_flow  # noqa: E402
from tools import seed_samples  # noqa: E402

GENERATOR = 'tools/ios_contract_fixtures.py'
FIXTURE = ROOT / 'ios/ObiKit/Tests/ObiCoreTests/Fixtures/sync-sequence.json'
ENTRY_FIXTURE = ROOT / 'ios/ObiKit/Tests/ObiEntryTests/Fixtures/record-needs.json'
TRADE_FIXTURE = ROOT / 'ios/ObiKit/Tests/ObiTradeTests/Fixtures/transactions.json'
FLOW_FIXTURE = ROOT / 'ios/ObiKit/Tests/ObiFlowTests/Fixtures/flow.json'
LISTING_EDIT_FIXTURE = ROOT / 'ios/ObiKit/Tests/ObiFlowTests/Fixtures/listing-edit.json'
DETAIL_FIXTURE = ROOT / 'ios/ObiKit/Tests/ObiEntryTests/Fixtures/copy-detail.json'
LOOKUP_FIXTURE = ROOT / 'ios/ObiKit/Tests/ObiCatalogTests/Fixtures/release-verification.json'
RESERVE_FIXTURE = ROOT / 'ios/ObiKit/Tests/ObiReserveTests/Fixtures/reservations.json'
ARTIST_FIXTURE = ROOT / 'ios/ObiKit/Tests/ObiArtistTests/Fixtures/artist-writes.json'
FIXED_TIME = datetime(2026, 12, 11, 12, tzinfo=timezone.utc)
FIXED_TIMESTAMP = int(FIXED_TIME.timestamp())


def build_sequence(data_dir):
    """每次业务写入后，沿两个生产路由共用的状态路径读取快照。"""
    ids = seed_samples.seed(data_dir)
    store = seed_samples.open_store(data_dir)
    services = Services(store=store)
    # 首次拉取前保留三张样本表及决定上架顺序的审计。其余灌库历史会在每步重复下发。
    baseline = store.backup()
    baseline['audit'] = [entry for entry in baseline['audit'] if entry['action'] == 'list']
    store.restore_backup(baseline)
    initial_backup = store.backup()
    steps = []

    def prepare():
        return state_sync.cached_state(services)

    def record_step(name):
        since = steps[-1]['changes']['cursor'] if steps else ''
        changes = services.sync_feed.changes(since, prepare)
        _, body, _, _ = prepare()  # /api/state 不带 If-None-Match 时返回这份正文。
        state = json.loads(body)
        steps.append({'name': name, 'changes': changes,
                      'expected': {table: state[table] for table in sync_feed.TABLES}})
        return state

    state = record_step('initial-reset')

    copy = next(row for row in state['records'] if row['id'] == ids['wywh'])
    store.save({'id': copy['id'], 'revision': copy['revision'], 'note': '示例：iPhone 补记副本备注'})
    record_step('edit-note')

    store.save({**dict(seed_samples.RECORDS)['dsotm-jp'], 'note': '示例：同版新增一份'})
    record_step('add-copy')

    store.bulk({'action': 'delete', 'ids': [ids['meddle']]})
    record_step('trash-copy')

    store.sell({'ids': [ids['court-jp']], 'prices': {ids['court-jp']: '150.00'},
                'date': '2026-10-01', 'channel': '示例二手平台'})
    record_step('sell-copy')

    store.ship({'ids': [ids['spiderland'], ids['natsukusa']], 'method': 'EMS', 'cost': '60.01',
                'packing': '5.01', 'date': '2026-10-02'})
    state = record_step('pack-shipment')

    store.set_modules({**state['modules']['enabled'], 'showcase': False})
    record_step('settings-only')

    # 恢复时按备份的行序写入。交换两张同日副本，保持每行派生字段相同。
    reordered = store.backup()
    records = reordered['records']
    positions = {row['id']: index for index, row in enumerate(records)}
    a, b = positions[ids['dsotm-jp']], positions[ids['wywh']]
    records[a], records[b] = records[b], records[a]
    store.restore_backup(reordered)
    record_step('reorder-copies')

    store.restore_backup(initial_backup)
    record_step('restore-drop')
    return {'generator': GENERATOR, 'steps': steps}


def build_listing_edit(data_dir):
    """编辑已上架副本并以真实路由核对其上架顺序和修改冲突。"""
    ids = seed_samples.seed(data_dir)
    store = seed_samples.open_store(data_dir)
    services = Services(store=store)
    record_id = ids['wywh']

    def read():
        return next(row for row in store.state()['records'] if row['id'] == record_id)

    before = read()
    request = {'mode': 'edit', 'entries': [
        {'id': record_id, 'revision': before['revision'], 'channel': '闲鱼',
         'url': 'https://www.goofish.com/item?id=0000000000000001'},
    ]}
    path = '/api/listing/details'
    raw = json.dumps(request, ensure_ascii=False, sort_keys=True, separators=(',', ':')).replace('/', r'\/').encode()
    handler, access, lock = routes.resolve_post(path)
    assert access is True

    def post(operation):
        response = Response(str(UUID(int=operation, version=4)), path)
        idempotency.dispatch(response, services, path, raw, request, handler, lock, session_json=True)
        return response

    saved, replay, stale = post(1), post(1), post(2)
    assert saved.status == replay.status == 200 and stale.status == 409
    assert replay.options['headers']['Idempotent-Replay'] == 'true'
    fields = ('id', 'revision', 'status', 'listed', 'listingChannel', 'listingUrl', 'listingOrder', 'xianyuItemId')

    def listing(row):
        return {key: row[key] for key in fields if key in row}

    return {'generator': GENERATOR, 'path': path, 'request': request, 'bodyUTF8': raw.decode(),
            'before': listing(before), 'after': listing(read()), 'result': saved.body, 'stale': stale.body}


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
    routes.api_stage_photo(upload, svc, photo)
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


def build_reserve(data_dir):
    """以固定样本副本走真实委托、交付和草稿写入路由。"""
    from server import purchase_drafts

    ids = seed_samples.seed(data_dir)
    store = seed_samples.open_store(data_dir)
    services = Services(store=store)
    steps = []

    def settings():
        raw = store.state()['settings']
        return {key: raw[key] for key in ('reservations-v1', 'purchase-drafts-v1') if key in raw}

    def post(name, path, body, *, status=200):
        handler, access, lock = routes.resolve_post(path)
        assert access is True
        request = json.dumps(body, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode()
        response = Response(str(UUID(int=len(steps) + 500, version=4)), path)
        before = settings()
        idempotency.dispatch(response, services, path, request, json.loads(request), handler, lock, session_json=True)
        assert response.status == status, (name, response.status, response.body)
        steps.append({'name': name, 'path': path, 'request': request.decode(), 'body': response.body,
                      'before': before, 'after': settings(), 'status': response.status})
        return response.body

    def act(name, action, *, status=200, revision=None, **fields):
        if revision is None:
            revision = settings().get('reservations-v1', {}).get('revision', 0)
        return post(name, '/api/reservations', {'action': action, 'expectedRevision': revision, **fields}, status=status)

    def item(title, artist='King Crimson', requirement='', note='', deposit=''):
        return {'title': title, 'artist': artist, 'requirement': requirement, 'note': note, 'deposit': deposit}

    created = act('new_order', 'new_order', customer={'name': '样本客户'},
                  order={'due': '2026-12-18', 'note': '样本委托', 'deposit': '10'},
                  items=[item('Red', deposit='20'), item('Discipline')])
    person, = created['people']
    order, = person['orders']
    pid, oid = person['id'], order['id']
    red, extra = [entry['id'] for entry in order['items']]
    act('save_person', 'save_person', person={'id': pid, 'name': '样本客户 A', 'note': '样本备注'})
    act('save_order', 'save_order', personId=pid, order={'id': oid, 'due': '2026-12-19', 'note': '',
                                                       'deposit': '10.00', 'deposits': {red: '21.50', extra: ''}})
    act('save_item', 'save_item', personId=pid, orderId=oid,
        item={'id': extra, **item('Discipline', requirement='初回限定')})
    act('found_without_copy', 'found', personId=pid, itemId=red, recordId=None)
    act('unlink_without_copy', 'unlink', personId=pid, itemId=red)
    act('found', 'found', personId=pid, itemId=red, recordId=ids['red'])
    act('unlink', 'unlink', personId=pid, itemId=red)
    act('stale', 'found', personId=pid, itemId=red, recordId=ids['red'], revision=0, status=409)
    act('refound', 'found', personId=pid, itemId=red, recordId=ids['red'])
    act('delete_item', 'delete_item', personId=pid, itemId=extra)
    result = act('add_items', 'add_items', personId='me', orderId='me',
                 items=[{key: value for key, value in item('The Dark Side of the Moon', 'Pink Floyd').items() if key != 'deposit'}])
    wanted, = result['mine']
    post('deliver', '/api/sales', {'ids': [ids['red']], 'prices': {ids['red']: '135'}, 'date': '2026-12-04',
                                   'fees': '0', 'postage': '0', 'packing': '0', 'channel': '私人',
                                   'address': '样本客户 A', 'orderId': '', 'note': '', 'currency': 'CNY',
                                   'reservation': pid})
    act('delete_locked_order', 'delete_order', personId=pid, orderId=oid, status=400)
    act('delete_locked_person', 'delete_person', personId=pid, status=400)
    spare = act('new_for_existing', 'new_order', customer={'id': pid},
                order={'due': '', 'note': '', 'deposit': ''}, items=[item('Islands')])
    act('delete_order', 'delete_order', personId=pid, orderId=spare['people'][0]['orders'][-1]['id'])
    other = act('new_other', 'new_order', customer={'name': '样本客户 B'},
                order={'due': '', 'note': '', 'deposit': ''}, items=[item('Larks’ Tongues in Aspic')])
    act('delete_person', 'delete_person', personId=other['people'][-1]['id'])

    with (patch.object(purchase_drafts, 'uuid4', side_effect=[UUID(int=800), UUID(int=801)]),
          patch.object(purchase_drafts, 'now', return_value=FIXED_TIME.replace(tzinfo=None).isoformat())):
        drafts = purchase_drafts.add(store, [
            {'title': 'Red', 'artist': 'King Crimson', 'price': '1800'},
            {'title': 'The Dark Side of the Moon', 'artist': 'Pink Floyd', 'price': '125', 'currency': 'CNY', 'wantedItemId': wanted['id']},
        ], via='MCP · 样本')['drafts']
    post('discard_draft', '/api/purchase-drafts/discard', {'id': drafts[0]['id']})
    new_record = dict(dict(seed_samples.RECORDS)['dsotm-jp'])
    new_record.update(obi='带侧标', releaseInfo={'format': 'CD', 'pendingRelease': '1', 'countryOverride': 'JP'})
    new_record.update(price='125', date='2026-12-04', location='样本购买渠道', currency='CNY',
                      purchaseDraft=drafts[1]['id'])
    saved = post('take_draft', '/api/records', new_record)
    assert settings()['reservations-v1']['mine'][0]['recordId'] == saved['ids'][0]
    post('take_draft_twice', '/api/records', new_record, status=409)
    return {'cases': steps, 'generator': GENERATOR}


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


def generate(builder=build_sequence, *, indent=0):
    """固定输入源，保留服务器生成的所有响应字段。"""
    ids = count(1)

    def next_uuid():
        return UUID(int=next(ids), version=4)

    rate_service = partial(seed_samples.RateService, now=lambda: FIXED_TIMESTAMP,
                           today=lambda: FIXED_TIME.date().isoformat())
    with (
        TemporaryDirectory(prefix='obi-ios-contract-') as data_dir,
        patch('storage.uid', new=lambda: next_uuid().hex),
        patch('storage.now', return_value=FIXED_TIME.replace(tzinfo=None).isoformat()),
        patch.object(seed_samples, 'RateService', new=rate_service),
        patch.object(sync_feed, 'time', return_value=FIXED_TIMESTAMP),
        patch.object(sync_feed, 'uuid4', new=next_uuid),
        patch.object(state_sync, 'version', return_value='dev'),
    ):
        sequence = builder(data_dir)
    return (json.dumps(sequence, ensure_ascii=False, sort_keys=True, indent=indent) + '\n').encode('utf-8')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='检查已生成的样例是否为最新字节，不写入文件')
    args = parser.parse_args()
    fixtures = [
        (FIXTURE, generate()),
        (TRADE_FIXTURE, generate(build_trades, indent=2)),
        (FLOW_FIXTURE, generate(build_flow)),
        (LISTING_EDIT_FIXTURE, generate(build_listing_edit, indent=2)),
        (DETAIL_FIXTURE, generate(build_detail)),
        (LOOKUP_FIXTURE, generate(build_lookup_verification)),
        (RESERVE_FIXTURE, generate(build_reserve)),
        (ARTIST_FIXTURE, generate(build_artist)),
        (ENTRY_FIXTURE, (json.dumps(build_record_needs(), ensure_ascii=False, sort_keys=True, indent=2) + '\n').encode()),
    ]
    for fixture, generated in fixtures:
        path = fixture.relative_to(ROOT)
        if args.check:
            if not fixture.is_file() or fixture.read_bytes() != generated:
                print(f'{path} 缺失或已过期。运行 python3 {GENERATOR} 重新生成。', file=sys.stderr)
                return 1
            print(f'{path} 与重新生成的样例逐字节一致。')
        else:
            fixture.write_bytes(generated)
            print(f'已生成 {path}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
