"""按已核实的同一轮观察更新商品。失败、待核实、交易和商品状态分开处理。"""
from contextlib import closing
import json

from domain import ConflictError, ValidationError
import domain_trade_sync as trade
from .listing_state import apply_verified
from .operation_refs import fields
from .xianyu_snapshot import KEY, digest, inventory, issues_for_client, now, seconds

REASONS = ('no_browser', 'login_required', 'skipped', 'verification', 'network', 'incomplete',
           'account_mismatch', 'unavailable')
OBSERVED = ('online', 'offline', 'sold', 'deleted', 'review', 'missing', 'conflict', 'unknown', 'promotion')
SKIPS = ('no_browser', 'login_required', 'skipped', 'account_mismatch')


def validate(args, snapshot, at):
    fields(args, ['plan'], ['reason', 'observations', 'sellerVerified', 'listComplete', 'newItemIds'])
    reason = args.get('reason')
    if 'reason' in args and reason not in REASONS:
        raise ValidationError('请使用规定的失败原因')
    for k in ('sellerVerified', 'listComplete'):
        if k in args and type(args[k]) is not bool:
            raise ValidationError('核实标记须为布尔值')
    obs, new = args.get('observations', []), args.get('newItemIds', [])
    if not isinstance(obs, list) or not isinstance(new, list) or len(new) > 500:
        raise ValidationError('观察结果或新增商品列表无效')
    if reason in SKIPS and (obs or new or args.get('listComplete')):
        raise ValidationError('未登录、跳过或账号不匹配时不得写入商品')
    if not args.get('sellerVerified') and (not reason or obs or new or args.get('listComplete')):
        raise ValidationError('须先核实卖家账号')
    known = {r['itemId'] for r in snapshot['rows'].values()}
    for item in new:
        trade._identifier(item, trade.ITEM_ID, '新增商品号')
        if item in known:
            raise ValidationError('已关联的商品不能当作新增')
    if len(new) != len(set(new)):
        raise ValidationError('新增商品号重复')
    found = {}
    for row in obs:
        fields(row, ['id', 'itemId', 'status'], ['price', 'verifiedAt'])
        rid = trade._identifier(row['id'], r'[0-9a-f]{32}', '副本编号')
        if rid in found or rid not in snapshot['rows'] or snapshot['rows'][rid]['itemId'] != row['itemId']:
            raise ValidationError('重复副本或商品号与本次清单不符')
        state = row['status']
        if state not in OBSERVED:
            raise ValidationError('未知的观察状态')
        if state == 'promotion' and 'price' in row:
            state = 'online'
        if ('price' in row) != (state == 'online'):
            raise ValidationError('只有核实在售的商品须填实际在售价')
        stamp = trade._verified_at(row.get('verifiedAt', at))
        if seconds(stamp, snapshot['startedAt']) < 0 or seconds(at, stamp) < 0:
            raise ValidationError('核实时间须在本轮开始和提交之间')
        found[rid] = dict(row, status=state, verifiedAt=stamp)
        if state == 'online':
            found[rid]['price'] = trade._amount(row['price'], '标价')
            if found[rid]['price'] == '0.00':
                raise ValidationError('在售标价须大于零')
    return found


def reconcile(store, db, base, current, obs, pending, complete):
    if current != base:
        return 'conflict'
    if base['problem']:
        return base['problem']
    if obs is None:
        return 'unchecked'
    state = obs['status']
    if state not in ('online', 'offline'):
        return state
    if base['verifiedAt'] and seconds(obs['verifiedAt'], base['verifiedAt']) <= 0:
        return 'stale'
    if state == 'offline':
        if not complete:
            return 'incomplete'
        if base['listed']:
            if not pending or pending['reason'] != 'confirm_offline' or pending.get('basis') != digest(base):
                return 'confirm_offline'
            if seconds(obs['verifiedAt'], pending['since']) < 300:
                return 'confirm_offline'
    request = dict(obs, revision=base['revision'], price=obs.get('price'))
    try:
        apply_verified(store, db, request, batch=True)
    except (ValidationError, ConflictError):
        return 'conflict'
    return None


def run(store, db, snapshot, doc, args, at):
    observed = validate(args, snapshot, at)
    rows = inventory(store, db)
    reason = args.get('reason')
    complete = bool(args.get('listComplete') and not reason)
    issues = doc.get('issues', {})
    verified, changes = 0, []
    for rid, base in snapshot['rows'].items():
        item = base['itemId']
        obs = observed.get(rid)
        if not obs and reason and not observed:
            continue
        pending = issues.get(item)
        issue = reconcile(store, db, base, rows.get(rid), obs, pending, complete)
        if issue:
            if issue == 'unchecked' and pending:
                continue
            same = pending and pending.get('basis') == digest(base) and pending['reason'] == issue
            issues[item] = dict(itemId=item, id=rid, reason=issue, basis=digest(base),
                                since=pending['since'] if same else at)
            continue
        issues.pop(item, None)
        verified += 1
        if base['listed'] != (obs['status'] == 'online') or obs.get('price', base['price']) != base['price']:
            changes.append(dict(itemId=item, status=obs['status'], price=obs.get('price', base['price'])))
    for item in args.get('newItemIds', []):
        issues[item] = dict(itemId=item, reason='unmatched', since=at)
    after = inventory(store, db)
    if complete:
        active = {r['itemId'] for r in after.values()} | set(args.get('newItemIds', []))
        active.update(row['itemId'] for row in snapshot['rows'].values())
        issues = {k:v for k,v in issues.items() if k in active}
    ok = complete and not issues and verified == len(rows) and rows.keys() == snapshot['rows'].keys()
    result = 'complete' if ok else 'partial'
    if reason and not observed:
        result = 'skipped' if reason in SKIPS else 'failed'
    attempt = dict(at=at, result=result, reason=reason or (None if ok else 'incomplete'),
                   verified=verified, changed=len(changes), total=len(rows))
    if ok:
        doc.update(lastCompleteAt=at, basis=digest(after))
    doc.update(lastAttempt=attempt, issues=issues, generation=doc.get('generation', 0)+1)
    return dict(lastAttempt=attempt, lastCompleteAt=doc.get('lastCompleteAt'), changes=changes, issues=issues_for_client(doc))


def commit(h, svc, args):
    ref = args.get('plan')
    snapshot = svc.operation_refs.read(h.operation_principal, 'xianyu-sync', ref)['value']
    store = svc.store
    with closing(store.connect()) as db, db:
        db.execute('BEGIN IMMEDIATE')
        store.require_module('trading', db)
        doc = store.meta_get(db, KEY) or {}
        if doc.get('request') == digest(args):
            h.stage = '回放'
            return doc['response']
        if doc.get('generation', 0) != snapshot['generation']:
            raise ConflictError('同步已提交或其他客户端已完成核对，请回读同步状态')
        result = run(store, db, snapshot, doc, args, now())
        doc.update(request=digest(args), response=result)
        db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', (KEY, json.dumps(doc, ensure_ascii=False)))
        store.audit(db, '闲鱼按需核对', result['lastAttempt'])
        return result
