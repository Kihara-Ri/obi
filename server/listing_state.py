"""闲鱼商品上架后的状态同步（MCP update_listing_status，trading:write）：改价、下架、重新上架。

前提是这件商品已用 record_listing_receipt 登记过回执，回执里的副本与 id 一致；回执本身不改，
最近一次同步存在 meta「xianyu-listing-state:<商品号>」。同一请求重放返回同一结果，可原样重试。
下架只去掉 Obi 的上架标记、保留商品链接；重新上架沿用原链接。价格只记在同步状态里，不进账本金额。
"""
from contextlib import closing
import json

from domain import ConflictError, ValidationError, clean_listing
import domain_trade_sync as trade
from storage import _mark_listed

STATE_PREFIX = 'xianyu-listing-state:'


def clean(data):
    trade._fields(data, ('id', 'revision', 'itemId', 'status', 'verifiedAt'), ('price',))
    if data['status'] not in ('online', 'offline'):
        raise ValidationError('status 只能是 online 或 offline')
    if type(data['revision']) is not int or data['revision'] < 0:
        raise ValidationError('副本版本无效')
    return {'id': trade._identifier(data['id'], r'[0-9a-f]{32}', '副本编号'), 'revision': data['revision'],
            'itemId': trade._identifier(data['itemId'], trade.ITEM_ID, '商品编号'), 'status': data['status'],
            'price': trade._amount(data['price'], '价格') if 'price' in data else None,
            'verifiedAt': trade._verified_at(data['verifiedAt'])}


def _result(record, request, price):
    listed = bool(record.get('listed')) and trade.listing_item_id(record) == request['itemId']
    return {'id': record['id'], 'itemId': request['itemId'], 'status': request['status'], 'price': price,
            'revision': record['revision'], 'listed': listed, 'url': trade.listing_url(request['itemId'])}


def update_listing_status(store, data):
    request = clean(data)
    with closing(store.connect()) as db, db:
        db.execute('BEGIN IMMEDIATE')
        store.require_module('trading', db)
        return apply_verified(store, db, request)


def apply_verified(store, db, request, *, batch=False):
    """共享上架回执校验，在调用方事务内执行。"""
    item = request['itemId']
    key = STATE_PREFIX + item
    receipt = store.meta_get(db, trade.RECEIPT_PREFIX + item)
    if not receipt or receipt['id'] != request['id']:
        raise ConflictError('这件商品还没有对应这张副本的上架回执，请先用 record_listing_receipt 登记')
    record = store.get(db, 'records', request['id'])
    previous = store.meta_get(db, key) or {}
    price = request['price'] or previous.get('price') or receipt['price']
    if previous.get('request') == request:          # 原样重试
        return _result(record, request, previous['price'])
    if record['revision'] != request['revision']:
        raise ConflictError('副本已变更，请重新读取 revision 后核对')
    on_item = trade.listing_item_id(record) == item
    before = dict(record)
    if request['status'] == 'offline':
        if not on_item or (not record.get('listed') and not batch):
            raise ConflictError('这张副本在 Obi 里已不是这件商品的在架状态')
        record.pop('listed', None)
    elif not record.get('listed'):
        if record.get('listingUrl') and not on_item:
            raise ConflictError('这张副本已有别的商品链接，请先核对')
        store._check_not_reserved(db, [record['id']])
        _mark_listed(record, clean_listing({'channel': trade.CHANNEL, 'url': trade.listing_url(item)}))
    elif not on_item:
        raise ConflictError('这张副本已挂在别的商品上，请先核对')
    if record != before:
        record['revision'] += 1
        store.put(db, 'records', record)
    db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', (key, json.dumps({'request': request, 'price': price}, ensure_ascii=False)))
    if not batch or record != before or price != (previous.get('price') or receipt['price']):
        store.audit(db, '同步闲鱼商品状态', {**request, 'price': price, 'before': before})
    return _result(record, request, price)

