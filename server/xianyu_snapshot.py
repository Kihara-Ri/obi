"""闲鱼核对范围与新鲜度。只读本地账本，不访问平台。"""
from collections import Counter
from contextlib import closing
from datetime import datetime, timezone
import hashlib
import json

import domain_trade_sync as trade
from domain import ValidationError
from .agent_auth import missing_scope
from .listing_state import STATE_PREFIX
from .operation_refs import fields

KEY = 'xianyu-sync-v1'
FRESH_SECONDS = 900


SYNC_SCOPES = ('listing:read', 'listing:sync')


def now():
    return datetime.now(timezone.utc).isoformat().replace('+00:00', 'Z')


def seconds(later, earlier):
    def parse(value):
        return datetime.fromisoformat(value.replace('Z', '+00:00'))
    return (parse(later) - parse(earlier)).total_seconds()


def digest(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, separators=(',', ':')).encode()).hexdigest()


def inventory(store, db, records=None):
    if records is None:
        records = store.rows(db, 'records')
    counts = Counter(trade.listing_item_id(r) for r in records)
    rows = {}
    for record in records:
        if record['status'] not in ('domestic', 'overseas'):
            continue
        item = trade.listing_item_id(record)
        if not item:
            continue
        rid = record['id']
        receipt = store.meta_get(db, trade.RECEIPT_PREFIX + item)
        state = store.meta_get(db, STATE_PREFIX + item) or {}
        problem = None
        if counts[item] != 1 or (receipt and receipt['id'] != rid):
            problem = 'conflict'
        elif not receipt:
            problem = 'missing_receipt'
        last = {} if problem else state.get('request') or receipt
        rows[rid] = dict(id=rid, revision=record['revision'], itemId=item, url=trade.listing_url(item),
                         artist=record['artist'], title=record['title'], listed=bool(record.get('listed')),
                         price=None if problem else state.get('price') or receipt['price'],
                         verifiedAt=last.get('verifiedAt'), status=last.get('status'), problem=problem)
    return rows


def issues_for_client(doc):
    return [{k: v for k, v in issue.items() if k != 'basis'} for issue in doc.get('issues', {}).values()]


def recent_complete(doc):
    last = doc.get('lastCompleteAt')
    attempt = doc.get('lastAttempt')
    return bool(last and attempt and attempt['result'] == 'complete'
                and 0 <= seconds(now(), last) < FRESH_SECONDS)


def summary(doc, rows):
    fresh = recent_complete(doc) and doc.get('basis') == digest(rows)
    return dict(lastCompleteAt=doc.get('lastCompleteAt'), lastAttempt=doc.get('lastAttempt'),
                fresh=fresh, reuseSeconds=FRESH_SECONDS,
                total=len(rows), pendingCount=len(doc.get('issues', {})))


def read(store):
    with closing(store.connect()) as db, db:
        db.execute('BEGIN')
        store.require_module('trading', db)
        doc = store.meta_get(db, KEY) or {}
        rows = inventory(store, db)
    return doc, rows


def status(h, svc, args):
    fields(args, [], ['details'])
    if type(args.get('details', False)) is not bool:
        raise ValidationError('details 须为布尔值')
    doc, rows = read(svc.store)
    return visible_summary(doc, rows, h.mcp_caller[1], args.get('details'))


def visible_summary(doc, rows, scopes, details=False):
    result = summary(doc, rows)
    if not missing_scope(SYNC_SCOPES, scopes):
        if details:
            result['issues'] = issues_for_client(doc)
            result['items'] = list(rows.values())
    else:
        result.pop('total')
        result.pop('pendingCount')
        if result['lastAttempt']:
            result['lastAttempt'] = {k: result['lastAttempt'][k] for k in ('at', 'result', 'reason')}
    return result


def prepare(h, svc, args):
    fields(args, [], ['force'])
    force = args.get('force', False)
    if type(force) is not bool:
        raise ValidationError('force 须为布尔值')
    doc, rows = read(svc.store)
    info = summary(doc, rows)
    if info['fresh'] and not force:
        return dict(**info, action='reuse')
    snapshot = dict(rows=rows, generation=doc.get('generation', 0), startedAt=now())
    ref = svc.operation_refs.issue(h.operation_principal, 'xianyu-sync', snapshot)
    return dict(**info, action='check', plan=ref, expiresIn=600, items=list(rows.values()),
                issues=issues_for_client(doc), startedAt=snapshot['startedAt'])
