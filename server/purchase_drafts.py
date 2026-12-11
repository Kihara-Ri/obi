"""待确认买入（MCP draft_purchase，purchase:draft）：Agent 只写草稿，不动账本。

草稿存在 meta「purchase-drafts-v1」，随 /api/state 的 settings 下发、随备份导出。所有者在 Obi 里点开草稿，
用平常的「添加专辑」表单核对发行版并保存：保存请求带 purchaseDraft，Store.save 在同一事务里删掉草稿
（草稿已不在则拒绝，防止重复入账）。草稿带 wantedItemId（为委托里某条找的）时，入账同时把那条记为已找到。也可以直接丢弃。同一商品链接已有待确认草稿时原样返回那一张，可重试。
"""
from contextlib import closing
import json
import re
from uuid import uuid4

import op_receipt
from domain import ConflictError, ValidationError, day, money, number
from storage import now

KEY = 'purchase-drafts-v1'
LIMIT = 100           # 待确认草稿上限
TEXT = {'artist': 200, 'title': 500, 'catalogNumber': 100, 'barcode': 40, 'location': 100, 'condition': 200,
        'note': 1000}
FIELDS = ('artist', 'title', 'currency', 'price', 'buyPostage', 'date', 'location', 'url', 'catalogNumber',
          'barcode', 'condition', 'note', 'wantedItemId')


def clean(item):
    if not isinstance(item, dict):
        raise ValidationError('每张草稿应为对象')
    unknown = set(item) - set(FIELDS)
    if unknown:
        raise ValidationError('草稿不认识的字段：' + '、'.join(sorted(unknown)))
    draft = {}
    for key, limit in TEXT.items():
        value = ' '.join(str(item.get(key) or '').split()) if key != 'note' else str(item.get(key) or '').strip()
        if len(value) > limit:
            raise ValidationError(f'{key} 最多 {limit} 字')
        if value:
            draft[key] = value
    for key, name in (('artist', '艺人'), ('title', '专辑名')):
        if key not in draft:
            raise ValidationError(f'请填写{name}')
    draft['currency'] = item.get('currency') or 'JPY'
    if draft['currency'] not in ('JPY', 'CNY'):
        raise ValidationError('币种只能是 JPY 或 CNY')
    price = number(item.get('price'), '标价')
    if price is None or price <= 0:
        raise ValidationError('标价应大于 0')
    draft['price'] = money(price)
    if item.get('buyPostage') not in (None, '', '0'):
        draft['buyPostage'] = money(number(item['buyPostage'], '买入运费'))
    if item.get('date'):
        draft['date'] = day(item['date'], '买入日期')
    url = str(item.get('url') or '').strip()
    if url:
        if len(url) > 500 or not re.fullmatch(r'https?://\S+', url):
            raise ValidationError('url 应是 http(s) 商品链接')
        draft['url'] = url
    if item.get('wantedItemId'):
        draft['wantedItemId'] = str(item['wantedItemId'])
    return draft


def pending(store, db):
    return list((store.meta_get(db, KEY) or {}).get('drafts', []))


def _save(_store, db, drafts):
    db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', (KEY, json.dumps({'drafts': drafts}, ensure_ascii=False)))


def add(store, items, via=None):
    if not isinstance(items, list) or not 1 <= len(items) <= 20:
        raise ValidationError('一次提交 1–20 张草稿')
    cleaned = [clean(i) for i in items]
    with closing(store.connect()) as db, db:
        db.execute('BEGIN IMMEDIATE')
        store.require_module('acquisition', db)
        drafts, out = pending(store, db), []
        for draft in cleaned:
            if draft.get('wantedItemId'):
                draft['wantedFor'] = wanted_for(store, db, draft['wantedItemId'])
            same = next((d for d in drafts if draft.get('url') and d.get('url') == draft['url']), None)
            if same:
                out.append(same)
                continue
            if len(drafts) >= LIMIT:
                raise ValidationError(f'待确认草稿已有 {LIMIT} 张，请先在 Obi 里处理')
            draft = {'id': uuid4().hex, **draft, 'createdAt': now(), **({'via': via} if via else {})}
            drafts.append(draft)
            out.append(draft)
        _save(store, db, drafts)
        store.audit(db, '记录买入草稿', {'ids': [d['id'] for d in out]})
    return {'drafts': out, 'pending': len(drafts)}


def wanted_for(store, db, item_id):
    """草稿为委托里哪条找的：校验条目还在、没交付，记下是谁要的（「自己」或客户称呼）供库存页显示。"""
    from .wanted import find
    store.require_module('trading', db)
    owner, _, item = find(store._reservations(db), item_id)
    if item['status'] == 'delivered':
        raise ValidationError('这条委托已交付，不用再买')
    return '自己' if owner['kind'] == 'mine' else owner['name']


def discard(store, draft_id):
    with closing(store.connect()) as db, db:
        db.execute('BEGIN IMMEDIATE')
        drafts = pending(store, db)
        kept = [d for d in drafts if d['id'] != draft_id]
        if len(kept) != len(drafts):
            _save(store, db, kept)
            store.audit(db, '丢弃买入草稿', {'id': draft_id})
        else:
            op_receipt.record(db)
    return {'ok': True, 'pending': len(kept)}


def take(store, db, draft_id):
    """Store.save 的同一事务里调用：取走草稿，已不在时报冲突。"""
    drafts = pending(store, db)
    draft = next((d for d in drafts if d['id'] == draft_id), None)
    if draft is None:
        raise ConflictError('这张买入草稿已经入账或被丢弃，请关闭表单')
    _save(store, db, [d for d in drafts if d['id'] != draft_id])
    return draft
