"""闲鱼发布前一次备齐（MCP prepare_listing）：文案、照片、定价、运费、所在地、同名副本和缺项。

定价按副本保存，运费和所在地可存成默认值，都在 meta「listing-plans-v1」，不进账本金额，也不改副本版本。
没存过运费时沿用最近一次上架回执里的方式。所在地回执里没有，只能由用户给一次。
"""
from contextlib import closing
import json

from covers import album_key, normalized
from domain import ValidationError
import domain_trade_sync as trade
from .agent_reads import copy_identity
from .listing_agent import package_preview
from .mcp_files import link
from .operation_refs import fields
from .xianyu_snapshot import inventory

KEY = 'listing-plans-v1'
STOCK = ('domestic', 'overseas')
MEDIUM = {'cd': 'CD', 'vinyl': 'LP黑胶唱片'}   # 闲鱼「存储介质」的选项名
MISSING = {
    'listed': '已是上架状态，改价用 update_listing_status',
    'salesCopy': '还没有上架文案，先写好并用 save_listing_copy 保存',
    'salesCopyReview': '文案保存后资料或照片变过，须重新核对',
    'photos': '还没有实物照片',
    'price': '还没定价，请用户给',
    'shipping': '还没定运费方式，请用户选',
    'location': '还没有公开所在地，请用户给，可用 saveDefaults 存为默认',
}


def clean(args):
    fields(args, ['id'], ['price', 'shipping', 'location', 'saveDefaults'])
    out = {}
    if 'price' in args:
        out['price'] = trade._amount(args['price'], '售价')
        if out['price'] == '0.00':
            raise ValidationError('售价须大于零')
    if 'shipping' in args:
        out['shipping'] = trade._shipping(args['shipping'])
    if 'location' in args:
        place = args['location']
        if not isinstance(place, str) or not 1 <= len(place.strip()) <= 40:
            raise ValidationError('所在地须为 1 到 40 字')
        out['location'] = place.strip()
    defaults = args.get('saveDefaults', False)
    if type(defaults) is not bool:
        raise ValidationError('saveDefaults 须为布尔值')
    if defaults and not out.keys() & {'shipping', 'location'}:
        raise ValidationError('存默认值时须同时给运费或所在地')
    return out, defaults


def _save(store, db, rid, given, defaults, records):
    doc = store.meta_get(db, KEY) or {}
    before = json.dumps(doc, sort_keys=True)
    stock = {r['id'] for r in records if r['status'] in STOCK}
    copies = {k: v for k, v in doc.get('copies', {}).items() if k in stock}   # 已卖出或删除的不留
    shared = dict(doc.get('defaults', {}))
    own = dict(copies.get(rid, {}))
    for key, value in given.items():
        if defaults and key != 'price':
            shared[key] = value
            own.pop(key, None)
        else:
            own[key] = value
    if own:
        copies[rid] = own
    doc = dict(defaults=shared, copies=copies)
    if json.dumps(doc, sort_keys=True) != before:
        db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', (KEY, json.dumps(doc, ensure_ascii=False)))
        store.audit(db, '保存上架设置', dict(id=rid, **given, saveDefaults=defaults))
    return doc


def _last_shipping(db):
    rows = [json.loads(r['data']) for r in
            db.execute('SELECT data FROM meta WHERE substr(key,1,?)=?', (len(trade.RECEIPT_PREFIX), trade.RECEIPT_PREFIX))]
    return max(rows, key=lambda r: r['verifiedAt'])['shipping'] if rows else None


def _settings(doc, rid, last):
    """每项给 value 和 source：copy 本张单独定的，default 默认值，lastListing 沿用上次发布。"""
    own, shared = doc.get('copies', {}).get(rid, {}), doc.get('defaults', {})
    out = {}
    for key in ('price', 'shipping', 'location'):
        value, source = own.get(key), 'copy'
        if value is None:
            value, source = shared.get(key), 'default'
        if value is None and key == 'shipping':
            value, source = last, 'lastListing'
        out[key] = dict(value=value, source=source if value is not None else None)
    return out


def _same_album(record, records, listings):
    def key(r):
        return normalized(r['artist']), album_key(r['title'])
    rows = []
    for other in records:
        if other['id'] == record['id'] or other['status'] not in STOCK or key(other) != key(record):
            continue
        item = listings.get(other['id'], {})
        rows.append(dict(copy_identity(other), title=other['title'], artist=other['artist'], obi=other.get('obi') or '',
                         listed=bool(other.get('listed')), itemId=item.get('itemId'), price=item.get('price')))
    return rows


def prepare(h, svc, args):
    given, defaults = clean(args)
    store, rid = svc.store, args['id']
    manifest = package_preview(store, {'id': rid})   # 同时确认副本存在、在库
    with closing(store.connect()) as db, db:
        db.execute('BEGIN IMMEDIATE')
        store.require_module('trading', db)
        records = store.rows(db, 'records')
        doc = _save(store, db, rid, given, defaults, records) if given else store.meta_get(db, KEY) or {}
        settings = _settings(doc, rid, _last_shipping(db))
        listings = inventory(store, db, records)
    record = next(r for r in records if r['id'] == rid)
    draft = manifest.get('salesCopy')
    gaps = dict(listed=manifest['listed'], salesCopy=not draft, salesCopyReview=bool(draft and draft['needsReview']),
                photos=not manifest['photoCount'], **{k: v['value'] is None for k, v in settings.items()})
    missing = [dict(code=k, message=MISSING[k]) for k, gap in gaps.items() if gap]
    album = manifest['facts']['album']
    return dict(id=rid, title=album['title'], artist=album['artist'], revision=manifest['revision'],
                photoRevision=manifest['photoRevision'], photoCount=manifest['photoCount'], photoOrder=manifest['photoOrder'],
                description=f"{draft['title']}\n\n{draft['body']}" if draft else None,
                medium=MEDIUM.get(manifest['facts']['copy']['medium']), **settings, ready=not missing, missing=missing,
                xianyuItemId=manifest['xianyuItemId'], sameAlbum=_same_album(record, records, listings),
                download=link(h, svc, manifest) if manifest['photoCount'] else None)
