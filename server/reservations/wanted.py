"""委托的 Agent 入口（reserve:read / reserve:write）：查在找的专辑、给出可选目标、加专辑、改状态、撤销刚加的。

新增和撤销在 wanted_plans，补缺及手机确认在 wanted_edits。共享 Store.change_reservations 事务。
"""
import re
import unicodedata

from domain import ValidationError, ConflictError
from domain_reservation_ops import entries, find
from server.catalog.lookup_cache import text_key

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
    with store.reader() as db:
        store.require_module('trading', db)
        return store._reservations(db)


def snapshot(store, revision):
    doc = load(store)
    if type(revision) is not int or revision < 0:
        raise ValidationError('需要当前清单版本')
    if revision != doc['revision']:
        raise ConflictError('请重新读取并核对委托')
    return doc


def view(owner, order, item):
    return {'id': item['id'], 'artist': item['artist'], 'title': item['title'], 'requirement': item['requirement'],
            'note': item['note'], 'status': item['status'], 'owner': owner, 'orderId': order['id'],
            'orderCreatedAt': order.get('createdAt') or None, 'recordId': item.get('recordId'),
            'via': item.get('via'), **{k: item.get(k) for k in ('albumId', 'source', 'year', 'cover')}}


def listing(store, q='', status='wanted'):
    if status not in ('wanted', 'found', 'open', 'all'): raise ValidationError('status 只能是 wanted / found / open / all')
    doc, needle = load(store), key('', q)[1:]
    rows = [view(*e) for e in entries(doc)
            if (status == 'all' or e[2]['status'] == status or (status == 'open' and e[2]['status'] != 'delivered'))
            and (not needle or needle in key(e[2]['artist'], e[2]['title']).replace('|', '')
                 or needle in key('', e[2]['requirement'])[1:])]
    return {'items': rows, 'total': len(rows), 'revision': doc['revision']}


def targets(store, album=None):
    """可选目标：同一张专辑已在找的条目 + 自己 + 有委托的客户（最近有委托的在前）。"""
    album = album or {}
    album = {k: str(album.get(k) or '').strip() for k in ('artist', 'title')}
    doc, want = load(store), (text_key(album['artist']), text_key(album['title']))
    matches = [view(*e) for e in entries(doc) if any(want) and e[2]['status'] != 'delivered' and (text_key(e[2]['artist']), text_key(e[2]['title'])) == want]
    people = sorted(doc['people'], key=lambda p: max([o['createdAt'] for o in p['orders']] or [p['createdAt']]), reverse=True)
    return {'view': 'target', 'album': album, 'matches': matches, 'revision': doc['revision'],
            'people': [{'personId': p['id'], 'name': p['name'],
                        'orders': [{'orderId': o['id'], 'createdAt': o['createdAt'],
                                    'wanted': sum(i['status'] == 'wanted' for i in o['items']), 'items': len(o['items'])}
                                   for o in sorted(p['orders'], key=lambda o: o['createdAt'], reverse=True)]}
                       for p in people]}


def set_status(store, item_id, status, revision, record_id=None):
    if status not in ('found', 'wanted'): raise ValidationError('status 只能是 found（已找到）或 wanted（撤回待找）')
    doc = snapshot(store, revision)
    owner, _, item = find(doc, item_id)
    if status == 'wanted' and item['status'] == 'wanted' or status == 'found' and item['status'] == 'found' and not record_id:
        return {'item': view(*find(doc, item_id)), 'revision': revision}
    else:
        request = ({'action': 'found', 'recordId': record_id or ''} if status == 'found' else {'action': 'unlink'})
        doc = store.change_reservations({**request, 'personId': owner['personId'], 'itemId': item_id,
                                         'expectedRevision': revision})
    return {'item': view(*find(doc, item_id)), 'revision': doc['revision']}
