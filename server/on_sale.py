"""闲鱼在售列表核对（MCP check_on_sale）：更新已登记商品的价格，找出 Obi 没登记或疑似重复的商品。

只凭列表能确定的事才写：副本在架、商品已有回执，才更新价格。上架标记不在这里改，
没看到的商品也不推断下架或售出，那些由 commit_xianyu_sync 按完整流程处理。
"""
from contextlib import closing

from covers import album_key, normalized
from domain import ConflictError, ValidationError
import domain_trade_sync as trade
from .agent_reads import copy_identity
from .listing_plan import STOCK
from .listing_state import apply_verified
from .operation_refs import fields
from .xianyu_snapshot import inventory, now, seconds

CUT = 6      # 列表标题会被截断：专辑名至少对上这么多字才算
SHORT = 4    # 《Red》《1989》这类短名还须对上艺人


def clean(args):
    fields(args, ['sellerVerified', 'total', 'verifiedAt', 'items'])
    if args['sellerVerified'] is not True:
        raise ValidationError('须先核实卖家账号')
    if type(args['total']) is not int or args['total'] < 0:
        raise ValidationError('在售总数无效')
    stamp = trade._verified_at(args['verifiedAt'])
    if seconds(now(), stamp) < -60:
        raise ValidationError('核实时间不能晚于现在')
    if not isinstance(args['items'], list) or len(args['items']) > 500:
        raise ValidationError('在售商品须为列表，最多 500 件')
    seen = {}
    for row in args['items']:
        fields(row, ['itemId', 'title'], ['price'])
        item = trade._identifier(row['itemId'], trade.ITEM_ID, '商品号')
        if item in seen:
            raise ValidationError(f'商品号 {item} 重复')
        if not isinstance(row['title'], str) or not row['title'].strip():
            raise ValidationError('商品标题不能为空')
        price = trade._amount(row['price'], '标价') if 'price' in row else None
        if price == '0.00':
            raise ValidationError('在售标价须大于零')
        seen[item] = dict(itemId=item, title=row['title'].strip(), price=price)
    if len(seen) > args['total']:
        raise ValidationError('商品比页面上的在售总数还多，请重新核对')
    return seen, stamp, len(seen) == args['total']


def matches(listing_title, record):
    text, name = normalized(listing_title), album_key(record['title'])
    if not name:
        return False
    if len(name) <= SHORT:
        return name in text and normalized(record['artist']) in text
    return name in text or any(text.endswith(name[:n]) for n in range(CUT, len(name)))


def _unregistered(row, records, listings):
    same = []
    for r in records:
        if r['status'] in STOCK and matches(row['title'], r):
            same.append(dict(copy_identity(r), title=r['title'], artist=r['artist'],
                             itemId=listings.get(r['id'], {}).get('itemId')))
    # 同名副本都已挂在别的商品上，这件就多出来了
    return dict(row, sameAlbum=same, duplicate=bool(same) and all(r['itemId'] for r in same))


def check(h, svc, args):
    seen, stamp, complete = clean(args)
    store = svc.store
    with closing(store.connect()) as db, db:
        db.execute('BEGIN IMMEDIATE')
        store.require_module('trading', db)
        records = store.rows(db, 'records')
        listings = inventory(store, db, records)
        by_item = {}
        for r in records:
            item = trade.listing_item_id(r)
            if item:
                by_item.setdefault(item, []).append(r)
        changes, review, unregistered, verified = [], [], [], 0
        for item, row in seen.items():
            linked = by_item.get(item)
            if not linked:
                unregistered.append(_unregistered(row, records, listings))
                continue
            copy = next((r for r in linked if r['id'] in listings), linked[0])
            base = listings.get(copy['id'])
            who = dict(id=copy['id'], itemId=item, title=copy['title'], artist=copy['artist'])
            reason = ('not_in_stock' if not base else base['problem'] or (not base['listed'] and 'not_listed')
                      or (seconds(stamp, base['verifiedAt']) < 0 and 'stale'))
            if reason:
                review.append(dict(who, reason=reason))
                continue
            if row['price'] is None:
                continue
            try:
                apply_verified(store, db, dict(id=copy['id'], revision=copy['revision'], itemId=item, status='online',
                                               price=row['price'], verifiedAt=stamp), batch=True)
            except (ValidationError, ConflictError):
                review.append(dict(who, reason='conflict'))
                continue
            verified += 1
            if row['price'] != base['price']:
                changes.append({**who, 'from': base['price'], 'to': row['price']})
        missing = [dict(id=b['id'], itemId=b['itemId'], title=b['title'], artist=b['artist'])
                   for b in listings.values() if b['listed'] and b['itemId'] not in seen]
    result = dict(complete=complete, seen=len(seen), verified=verified, priceChanges=changes,
                  unregistered=unregistered, needsReview=review)
    if complete:
        result['notSeen'] = missing
    return result
