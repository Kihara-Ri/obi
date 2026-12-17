"""MCP 补充读取：更正前查副本当前版本（record:correct）、对账时列出未完成的闲鱼订单（trading:write）。

两者只读、不带金额以外的私人资料；结果形状与写入工具的参数对应（副本 id + revision、闲鱼订单号）。
"""
from contextlib import closing
import json

from domain import NotFoundError, ValidationError
import domain_trade_sync as trade_sync
from .copy_search import lookup_value, matches_copy

PAGE_SIZE = 20
STATUS = {'domestic': 'held', 'overseas': 'held', 'transit': 'in_transit',
          'shipping': 'sale_pending', 'sold': 'resold', 'trash': 'removed'}


def copy_view(record):
    release = record.get('releaseInfo') or {}
    return {'id': record['id'], 'revision': record.get('revision', 1), 'artist': record.get('artist') or '',
            'title': record.get('title') or '', 'catalogNumber': release.get('catalogNumber') or None,
            'barcode': release.get('barcode') or None, 'format': release.get('format') or None,
            'status': STATUS.get(record.get('status'), record.get('status')),
            'location': record['status'] if record.get('status') in ('domestic', 'overseas') else None,
            'label': record.get('label') or None}   # 运输批次编号（如 261209-07），编号上线前运回的为 null


def copy_identity(record):
    view = copy_view(record)
    return {k: view[k] for k in ('id', 'revision', 'status', 'location', 'catalogNumber', 'barcode')}


def find_copies(svc, args):
    """按 id，或按名称 / 唱片编号 / 条码，返回副本的当前标题、编号与 revision。"""
    if args.keys() - {'id', 'q', 'by', 'offset'}:
        raise ValidationError('仅接受 id、q、by 和 offset')
    offset = args.get('offset') or 0
    if type(offset) is not int or offset < 0:
        raise ValidationError('offset 需为非负整数')
    with closing(svc.store.connect()) as db:
        records = svc.store.rows(db, 'records')
    if isinstance(args.get('id'), str) and args['id'].strip():
        found = [r for r in records if r['id'] == args['id'].strip()]
        if not found:
            raise NotFoundError('找不到该副本')
        return {'copies': [copy_view(found[0])], 'total': 1, 'nextOffset': None}
    term = args.get('q')
    if not isinstance(term, str) or not term.strip() or len(term) > 200:
        raise ValidationError('请给副本 id，或 1–200 字的查找内容')
    by = args.get('by') or 'text'
    value = lookup_value(by, term.strip())
    copies = sorted((copy_view(r) for r in records if matches_copy(r, by, value)),
                    key=lambda c: (c['status'] == 'removed', c['artist'].casefold(), c['title'].casefold()))
    end = offset + PAGE_SIZE
    return {'copies': copies[offset:end], 'total': len(copies), 'nextOffset': end if end < len(copies) else None}


def current_copy(svc, rid):
    """更正遇到版本冲突时，把副本现状交回 Agent 核对。"""
    with closing(svc.store.connect()) as db:
        row = db.execute('SELECT data FROM records WHERE id=?', (rid,)).fetchone()
    return copy_view(json.loads(row['data'])) if row else None


def open_orders(svc, args):
    """售出中的闲鱼订单：还差买家收货、到账日期中的哪几项，按付款日期从早到晚。"""
    if args:
        raise ValidationError('这个工具不接受参数')
    svc.store.require_module('trading')
    with closing(svc.store.connect()) as db:
        sales = [s for s in svc.store.rows(db, 'sales')
                 if s.get('status') == 'shipping' and trade_sync.xianyu_channel(s.get('channel'))]
        titles = {}
        for sale in sales:
            for item in sale['items']:
                row = db.execute('SELECT data FROM records WHERE id=?', (item['recordId'],)).fetchone()
                if row:
                    r = json.loads(row['data'])
                    titles[item['recordId']] = f"{r.get('artist') or ''} — {r.get('title') or ''}".strip(' —')
    orders = []
    for sale in sorted(sales, key=lambda s: (s['date'], s['id'])):
        facts = sale.get('xianyuSettlement', {})
        received, settled = bool(facts.get('buyerReceived')), facts.get('settledDate') or None
        orders.append({'orderId': str(sale.get('orderId') or '').strip() or None, 'saleId': sale['id'],
                       'paidDate': sale['date'], 'gross': sale.get('gross'),
                       'items': [titles.get(i['recordId'], i['recordId']) for i in sale['items']],
                       'buyerReceived': received, 'settledDate': settled,
                       'missing': [k for k, done in (('buyerReceived', received), ('settledDate', settled)) if not done]})
    return {'orders': orders, 'count': len(orders)}
