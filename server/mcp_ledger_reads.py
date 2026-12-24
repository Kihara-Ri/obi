"""Scoped projections for inventory, quality checks, settled profit and customer balances."""
from collections import Counter
from contextlib import closing
from datetime import date
from decimal import Decimal

from domain import ValidationError, day, money
from .record_requirements import metadata_needs
from .operation_refs import fields


def pick(row, names):
    return {k: row[k] for k in names.split() if k in row}


def page(rows, args):
    start = args.get('offset', 0)
    if type(start) is not int or start < 0:
        raise ValidationError('offset 须为非负整数')
    return dict(items=rows[start:start+40], total=len(rows), nextOffset=start+40 if start+40 < len(rows) else None)


def reservations(store):
    store.require_module('trading')
    with closing(store.connect()) as db:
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
            items = [pick(i, 'id artist title status recordId deposit saleId requirement note') for i in order['items']]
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
        when = s['date']
        if kind == 'profit':
            if s['status'] not in ('complete', 'returned', 'refunded'):
                continue
            when = s.get('receivedDate') or s.get('refundDate') or ''
        if not start <= when <= end:
            continue
        for item in s['items']:
            r = records.get(item['recordId'], {})
            row = pick(s, 'id date status method currency packingCurrency dutyCurrency receivedDate refundDate channel')
            row.update(pick(s, 'cost costOriginal packing packingOriginal duty dutyOriginal gross grossOriginal fees postage '
                               'deposit due balancePaid awaitingShip shippedDate buyer'))
            row.update(pick(r, 'artist title'), item=pick(item, 'recordId gross net profit refund fees packing postage cost duty'))
            rows.append(row)
            if kind == 'profit':
                totals[0] += Decimal(item['net'])
                if item.get('profit') is None:
                    unknown += 1
                else:
                    totals[1] += Decimal(item['profit'])
    result = page(rows, args)
    if kind == 'profit':
        result.update(net=money(totals[0]), knownProfit=money(totals[1]) if len(rows)>unknown else None,
                      unknownCount=unknown, currency='CNY')
    return result
