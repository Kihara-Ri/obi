"""委托的 Agent 入口（reserve:read / reserve:write）：查在找的专辑、给出可选目标、加专辑、改状态、撤销刚加的。

写入一律经 Store.change_reservations（同一套校验、全清单版本号与审计）；这里只做查找、去重和把结果整理成
Agent 与对话卡片用的形状。目标必须明确（自己 / 某位客户的某次委托 / 新委托 / 新客户），缺了就报 needs_choice，
让客户端弹出选项由用户点选，不替用户猜。定金、交付、删客户都不开放。
"""
from contextlib import closing
import re
import unicodedata

from domain import ValidationError
from domain_reservations import ME, _id
from .mcp_errors import error

ROLE = {'mine': '自己想要', 'customer': '客户委托'}


class NeedsChoice(Exception):
    def __init__(self, data): super().__init__(data['message']); self.data = data


def module_on(store, name, db=None):
    try: store.require_module(name, db); return True
    except ValidationError: return False


def key(artist, title):
    norm = lambda s: re.sub(r'[\s\W_]+', '', unicodedata.normalize('NFKC', s or '').casefold())
    return norm(artist) + '|' + norm(title)


def load(store):
    with closing(store.connect()) as db:
        store.require_module('trading', db)
        return store._reservations(db)


def entries(doc):
    """(归属, 委托, 条目)：自己想要的 personId = me。"""
    me = {'kind': 'mine', 'personId': ME, 'name': '我'}
    for item in doc['mine']:
        yield me, {'id': ME, 'createdAt': ''}, item
    for p in doc['people']:
        owner = {'kind': 'customer', 'personId': p['id'], 'name': p['name']}
        for o in p['orders']:
            for item in o['items']:
                yield owner, o, item


def view(owner, order, item):
    return {'id': item['id'], 'artist': item['artist'], 'title': item['title'], 'requirement': item['requirement'],
            'note': item['note'], 'status': item['status'], 'owner': owner, 'orderId': order['id'],
            'orderCreatedAt': order.get('createdAt') or None, 'recordId': item.get('recordId'),
            'via': item.get('via'), 'cover': item.get('cover')}


def find(doc, item_id):
    _id(item_id, '条目编号')
    for owner, order, item in entries(doc):
        if item['id'] == item_id: return owner, order, item
    raise ValidationError('委托里没有这条专辑，请重新查询')


def listing(store, q='', status='wanted'):
    if status not in ('wanted', 'found', 'open', 'all'): raise ValidationError('status 只能是 wanted / found / open / all')
    doc, needle = load(store), key('', q)[1:]
    rows = [view(*e) for e in entries(doc)
            if (status == 'all' or e[2]['status'] == status or (status == 'open' and e[2]['status'] != 'delivered'))
            and (not needle or needle in key(e[2]['artist'], e[2]['title']).replace('|', '')
                 or needle in key('', e[2]['requirement'])[1:])]
    return {'items': rows, 'total': len(rows), 'revision': doc['revision']}


def targets(store, album):
    """可选目标：同一张专辑已在找的条目 + 自己 + 有委托的客户（最近有委托的在前，最多 30 位）。"""
    album = {k: str(album.get(k) or '').strip() for k in ('artist', 'title', 'requirement', 'note')}
    if not album['artist'] and not album['title']: raise ValidationError('请给出艺人或专辑名')
    doc, want = load(store), key(album['artist'], album['title'])
    matches = [view(*e) for e in entries(doc) if e[2]['status'] != 'delivered' and key(e[2]['artist'], e[2]['title']) == want]
    people = sorted(doc['people'], key=lambda p: max([o['createdAt'] for o in p['orders']] or [p['createdAt']]), reverse=True)
    return {'view': 'target', 'album': album, 'matches': matches, 'revision': doc['revision'],
            'people': [{'personId': p['id'], 'name': p['name'],
                        'orders': [{'orderId': o['id'], 'createdAt': o['createdAt'],
                                    'wanted': sum(i['status'] == 'wanted' for i in o['items']), 'items': len(o['items'])}
                                   for o in sorted(p['orders'], key=lambda o: o['createdAt'], reverse=True)[:5]]}
                       for p in people[:30]]}


def _choice(store, items):
    first = (items or [{}])[0] if isinstance(items, list) else {}
    data = targets(store, first if isinstance(first, dict) else {})
    return NeedsChoice(error('needs_choice', '还没指定加给谁：请让用户选（自己想要 / 哪位客户的哪次委托 / 新客户）',
                             hint='调用 choose_wanted_target 弹出选项；客户端不能显示卡片时，把选项编号列给用户', **data))


def add(store, target, items, revision, via):
    if not isinstance(items, list) or not 1 <= len(items) <= 20: raise ValidationError('一次加 1–20 张专辑')
    if not isinstance(target, dict) or target.get('kind') not in ('mine', 'order', 'new_order', 'new_customer'):
        raise _choice(store, items)
    kind, doc = target['kind'], load(store)
    clean = [{'artist': str(i.get('artist') or ''), 'title': str(i.get('title') or ''),
              'requirement': str(i.get('requirement') or ''), 'note': str(i.get('note') or ''), 'via': via or ''}
             for i in items if isinstance(i, dict)]
    if len(clean) != len(items): raise ValidationError('每张专辑应为对象')
    existing, fresh, place = [], clean, None
    if kind in ('mine', 'order'):
        pid = ME if kind == 'mine' else target.get('personId')
        oid = ME if kind == 'mine' else target.get('orderId')
        place = [(o, i) for owner, o, i in entries(doc) if owner['personId'] == pid and o['id'] == oid]
        if kind == 'order' and not place and not any(p['id'] == pid and any(o['id'] == oid for o in p['orders'])
                                                     for p in doc['people']):
            raise _choice(store, items)
        have = {key(i['artist'], i['title']): i['id'] for _, i in place if i['status'] == 'wanted'}
        existing = [have[key(c['artist'], c['title'])] for c in clean if key(c['artist'], c['title']) in have]
        fresh = [c for c in clean if key(c['artist'], c['title']) not in have]
        request = {'action': 'add_items', 'personId': pid, 'orderId': oid, 'items': fresh}
    elif kind == 'new_order':
        request = {'action': 'new_order', 'customer': {'id': target.get('personId')}, 'order': {}, 'items': fresh}
    else:
        name = str(target.get('name') or '').strip()
        if not name: raise ValidationError('新客户需要称呼，请先问用户')
        request = {'action': 'new_order', 'customer': {'name': name}, 'order': {}, 'items': fresh}
    before = {e[2]['id'] for e in entries(doc)}
    people_before, orders_before = {p['id'] for p in doc['people']}, {o['id'] for p in doc['people'] for o in p['orders']}
    if fresh:
        doc = store.change_reservations({**request, 'expectedRevision': revision})
    rows = {e[2]['id']: view(*e) for e in entries(doc)}
    added = [rows[i] for i in rows if i not in before]
    where = (added or [rows[i] for i in existing] or [None])[0]
    created = {'person': bool(where) and where['owner']['personId'] not in people_before and where['owner']['kind'] == 'customer',
               'order': bool(where) and where['orderId'] not in orders_before and where['orderId'] != ME}
    return {'view': 'added', 'added': added, 'existing': [rows[i] for i in existing], 'created': created,
            'target': where and {'kind': where['owner']['kind'], 'personId': where['owner']['personId'],
                                 'name': where['owner']['name'], 'orderId': where['orderId']},
            'revision': doc['revision']}


def set_status(store, item_id, status, revision, record_id=None):
    if status not in ('found', 'wanted'): raise ValidationError('status 只能是 found（已找到）或 wanted（撤回待找）')
    owner, _, item = find(load(store), item_id)
    if status == 'wanted' and item['status'] == 'wanted' or status == 'found' and item['status'] == 'found' and not record_id:
        doc = load(store)                      # 已是目标状态：原样返回，可重试
    else:
        request = ({'action': 'found', 'recordId': record_id or ''} if status == 'found' else {'action': 'unlink'})
        doc = store.change_reservations({**request, 'personId': owner['personId'], 'itemId': item_id,
                                         'expectedRevision': revision})
    return {'item': view(*find(doc, item_id)), 'revision': doc['revision']}


def withdraw(store, item_ids, revision, created=None):
    """撤销卡片上刚加的：只删经 MCP 加入、仍在待找的条目；随之空出来的新委托 / 新客户一起删。"""
    if not isinstance(item_ids, list) or not 1 <= len(item_ids) <= 20: raise ValidationError('请给出要撤销的条目')
    doc, created = load(store), created if isinstance(created, dict) else {}
    for iid in item_ids:
        owner, order, item = find(doc, iid)
        if not item.get('via', '').startswith('MCP') or item['status'] != 'wanted':
            raise ValidationError('只能撤销经 Agent 加入、还在待找的专辑')
        doc = store.change_reservations({'action': 'delete_item', 'personId': owner['personId'], 'itemId': iid,
                                         'expectedRevision': revision})
        revision = doc['revision']
    if created.get('order') and owner['kind'] == 'customer':
        person = next(p for p in doc['people'] if p['id'] == owner['personId'])
        if any(o['id'] == order['id'] and not o['items'] for o in person['orders']):
            doc = store.change_reservations({'action': 'delete_order', 'personId': person['id'], 'orderId': order['id'],
                                             'expectedRevision': revision})
            revision = doc['revision']
        person = next(p for p in doc['people'] if p['id'] == owner['personId'])
        if created.get('person') and not person['orders']:
            doc = store.change_reservations({'action': 'delete_person', 'personId': person['id'], 'expectedRevision': revision})
    return {'withdrawn': item_ids, 'revision': doc['revision']}


def link_found(store, db, item_id, record_id):
    """待确认买入入账时（Store.save 的同一事务）：草稿关联的委托条目若还在待找，记为已找到并关联这张。"""
    from domain_reservations import linked_ids
    if not module_on(store, 'trading', db): return None
    doc = store._reservations(db)
    try: owner, _, item = find(doc, item_id)
    except ValidationError: return None
    if item['status'] != 'wanted' or record_id in linked_ids(doc): return None
    item['status'] = 'found'; item['recordId'] = record_id; item.pop('lastRecordId', None)
    before = doc['revision']
    store._put_reservations(db, doc)
    store.audit(db, '想要的专辑已入手' if owner['kind'] == 'mine' else '预定已找到',
                {'itemId': item_id, 'recordId': record_id, 'from': 'purchaseDraft', 'beforeRevision': before,
                 'afterRevision': doc['revision']})
    return owner['name']
