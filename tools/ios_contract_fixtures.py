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
