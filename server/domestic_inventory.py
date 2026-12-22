"""The listing queue starts from physical copies, independently of purchases or releases."""
import re
from contextlib import closing
from urllib.parse import parse_qs, urlsplit

from domain import ModuleDisabledError, ValidationError, release_medium
from . import xianyu_snapshot
from .agent_reads import copy_identity
from .agent_auth import missing_scope, scope_guard
from .listing_context import sales_copy

PATH = '/api/inventory/domestic'
SCOPE = 'inventory:read'
PAGE_SIZE = 50
MCP_PAGE_SIZE = 200
authorize_inventory = scope_guard(SCOPE, '国内实物库存')


def _copy(record):
    info = record.get('releaseInfo') or {}
    return {
        **{key: record[key] for key in ('id', 'artist', 'title', 'status')},
        'catalogNumber': info.get('catalogNumber'), 'format': info.get('format'),
        'listed': bool(record.get('listed')), 'photoCount': record.get('photoCount', 0),
        'photoRevision': record.get('photoRevision', 0),
    }


def _facets(record):
    """MCP 盘点的筛选依据。文案只说有没有，正文仍须上架资料权限。"""
    return {'medium': release_medium(record.get('releaseInfo')) or None, 'label': record.get('label') or None,
            'hasSalesCopy': bool(sales_copy(record))}


def _filters(params):
    chosen = {k: params.pop(k) for k in ('medium', 'label', 'hasSalesCopy') if k in params}
    if chosen.get('medium', 'cd') not in ('cd', 'vinyl', 'other'):
        raise ValidationError('medium 仅接受 cd、vinyl 或 other')
    if not isinstance(chosen.get('label', '-'), str) or not chosen.get('label', '-').strip():
        raise ValidationError('label 须为运输批次编号')
    if type(chosen.get('hasSalesCopy', True)) is not bool:
        raise ValidationError('hasSalesCopy 仅接受布尔值')
    return chosen


def _sync(store, db, records, scopes):
    try:
        store.require_module('trading', db)
    except ModuleDisabledError:
        return None
    doc = store.meta_get(db, xianyu_snapshot.KEY) or {}
    # 过期且无明细权限时不需要重建全部商品关联，即可判定不可复用。
    need_rows = xianyu_snapshot.recent_complete(doc) or not missing_scope(xianyu_snapshot.SYNC_SCOPES, scopes)
    rows = xianyu_snapshot.inventory(store, db, records) if need_rows else {}
    return xianyu_snapshot.visible_summary(doc, rows, scopes)


def domestic_inventory(store, offset, *, scopes=None, summary_only=False, filters=None):
    with closing(store.connect()) as db, db:
        db.execute('BEGIN')
        records = store.rows(db, 'records')
        sync = _sync(store, db, records, scopes) if scopes is not None else None
    copies = [r for r in records if r['status'] == 'domestic']
    if filters:
        copies = [r for r in copies if filters.items() <= _facets(r).items()]
    result = dict(totalCopies=len(copies), unlistedCopies=sum(not r.get('listed') for r in copies))
    if scopes is not None:
        photos = [r for r in copies if r.get('photoCount', 0)]
        result.update(withPhotos=len(photos), unlistedWithPhotos=sum(not r.get('listed') for r in photos),
                      xianyuSync=sync)
    if summary_only:
        return dict(result, copies=[], nextOffset=None)
    copies.sort(key=lambda row: (row['artist'].casefold(), row['title'].casefold(), row['id']))
    end = offset + (MCP_PAGE_SIZE if scopes is not None else PAGE_SIZE)
    items = [{**_copy(r), **({**copy_identity(r), **_facets(r)} if scopes is not None else {})} for r in copies[offset:end]]
    return dict(result, copies=items, nextOffset=end if end < len(copies) else None)


def api_domestic_inventory(h, svc):
    params = parse_qs(urlsplit(h.path).query, keep_blank_values=True, max_num_fields=2)
    offsets = params.get('offset', ['0'])
    if params.keys() - {'offset'} or len(offsets) != 1 or not re.fullmatch(r'[0-9]{1,15}', offsets[0]):
        raise ValidationError('只接受非负整数 offset')
    h.send(inventory_page(svc, {'offset': int(offsets[0])}))


def inventory_page(svc, params, *, scopes=None):
    params = dict(params)
    summary = params.pop('summaryOnly', False) if scopes is not None else False
    filters = _filters(params) if scopes is not None else {}
    if type(summary) is not bool:
        raise ValidationError('summaryOnly 仅接受布尔值')
    offset = params.get('offset', 0)
    if params.keys() - {'offset'} or type(offset) is not int or not 0 <= offset < 10**15:
        raise ValidationError('只接受非负整数 offset')
    return domestic_inventory(svc.store, offset, scopes=scopes, summary_only=summary, filters=filters)
