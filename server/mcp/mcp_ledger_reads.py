"""Scoped projections for inventory, quality checks, settled profit and customer balances."""
from collections import Counter
from datetime import date
from decimal import Decimal

from domain import ValidationError, day, money
from server.inventory.record_requirements import metadata_needs
from server.operations.operation_refs import fields


def pick(row, names):
    return {k: row[k] for k in names.split() if k in row}


def page(rows, args):
    start = args.get('offset', 0)
    if type(start) is not int or start < 0:
        raise ValidationError('offset 须为非负整数')
    return dict(items=rows[start:start+40], total=len(rows), nextOffset=start+40 if start+40 < len(rows) else None)


def settled(sale):
    """利润按发生的月份给出：[(日期, 逐张 (到手, 利润))]。收货后才退的分成两笔，到账当月不变，差额记在退款当月。"""
    now = [(Decimal(i['net']), None if i.get('profit') is None else Decimal(i['profit'])) for i in sale['items']]
    if sale['status'] == 'complete' or not sale.get('receivedDate'):
        return [(sale.get('receivedDate') or sale.get('refundDate') or '', now)]
    first = [(Decimal(i['netBefore']), None if i.get('profitBefore') is None else Decimal(i['profitBefore'])) for i in sale['items']]
    # 成本待补的，到账那笔算不出利润；退货后的损失不依赖成本，仍然计入
    later = [(n - b, p - q if None not in (p, q) else p) for (n, p), (b, q) in zip(now, first)]
    return [(sale['receivedDate'], first), (sale['refundDate'], later)]


def reservations(store):
    store.require_module('trading')
    with store.reader() as db:
        return store._reservations(db)


def customers(_h, svc, args):
    fields(args, [], ['q', 'offset'])
    doc = reservations(svc.store)
    rows = []
    for person in doc['people']:
        if args.get('q', '').casefold() not in person['name'].casefold():
            continue
        orders = []
        for order in person['orders']:
            items = [pick(i, 'id artist title status recordId price deposit postage packing saleId requirement note') for i in order['items']]
            orders.append(dict(pick(order, 'id createdAt due note deposit depositSaleId'), items=items))
        rows.append(dict(id=person['id'], name=person['name'], note=person.get('note', ''), orders=orders))
    return dict(page(rows, args), revision=doc['revision'])


def key(r):
    return tuple(' '.join(r.get(k, '').casefold().split()) for k in ('artist', 'title'))


def inventory(_h, svc, args):
    fields(args, [], ['q', 'id', 'status', 'offset', 'minDays', 'issue'])
    records = [r for r in svc.store.state()['records'] if (r['status'] == 'trash') == (args.get('status') == 'trash')]
    counts = Counter(map(key, records))
    rows = []
    for r in records:
        if args.get('status', r['status']) != r['status'] or args.get('id', r['id']) != r['id']:
            continue
        info = r.get('releaseInfo') or {}
        identifiers = pick(info, 'barcode catalogNumber edition country releaseDate')
        if args.get('q', '').casefold() not in ' '.join((*key(r), *identifiers.values(), r.get('label',''))).casefold():
            continue
        age = (date.today() - date.fromisoformat(r['date'])).days if r.get('date') else None
        if 'minDays' in args and (age is None or age < args['minDays'] or r['status'] not in ('domestic','overseas','transit')):
            continue
        missing = metadata_needs(r) + [k for k in ('releaseDate', 'label', 'catalogNumber') if not info.get(k)]
        issues = [k for k, v in [('duplicate', counts[key(r)] > 1), ('cost', r['cost'] is None),
                                 ('metadata', missing), ('cover', not r.get('cover'))] if v]
        if args.get('issue') and args['issue'] not in issues:
            continue
        rows.append(dict(pick(r, 'id revision title artist date status price currency cost listed shipmentId saleId label '
                              'location fees buyPostage coupon actual askPrice listingChannel listingUrl'),
                         identifiers=identifiers, daysSincePurchase=age, issues=issues, missing=missing))
    return page(rows, args)


def ledger(_h, svc, args):
    fields(args, ['kind'], ['offset', 'id', 'status', 'from', 'to'])
    state = svc.store.state()
    kind = args['kind']
    rows = []
    totals = [Decimal(0), Decimal(0)]
    unknown = 0
    start, end = (day(args[k]) if k in args else default for k, default in [('from',''), ('to','9999-12-31')])
    if start > end:
        raise ValidationError('起止日期顺序不正确')
    records = {r['id']:r for r in state['records']}
    for s in state['shipments' if kind == 'shipments' else 'sales']:
        if args.get('id', s['id']) != s['id'] or args.get('status', s['status']) != s['status']:
            continue
        entries = [(s['date'], None)]
        if kind == 'profit':
            if s['status'] not in ('complete', 'returned', 'refunded'):
                continue
            entries = settled(s)
        for item, amounts in [(i, a and a[n]) for when, a in entries if start <= when <= end for n, i in enumerate(s['items'])]:
            r = records.get(item['recordId'], {})
            row = pick(s, 'id date status method currency packingCurrency dutyCurrency receivedDate refundDate channel')
            row.update(pick(s, 'cost costOriginal packing packingOriginal duty dutyOriginal gross grossOriginal fees postage '
                               'deposit due balancePaid awaitingShip shippedDate buyer'))
            row.update(pick(r, 'artist title'), item=pick(item, 'recordId gross net profit refund fees packing postage cost duty'))
            rows.append(row)
            if kind == 'profit':
                net, profit = amounts
                row['item'].update(net=money(net), profit=None if profit is None else money(profit))
                totals[0] += net
                if profit is None:
                    unknown += 1
                else:
                    totals[1] += profit
    result = page(rows, args)
    if kind == 'profit':
        result.update(net=money(totals[0]), knownProfit=money(totals[1]) if len(rows)>unknown else None,
                      unknownCount=unknown, currency='CNY')
    return result
