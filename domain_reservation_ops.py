"""预定的写操作：按 action 修改已 clean 的预定单，以及记录售出 / 撤销时的交付与回退。

数据形状与校验见 domain_reservations.py；本模块同样是纯函数，事务、副本校验和审计在 storage.py。
"""
from decimal import Decimal

from domain_common import ValidationError
from domain_reservations import (LIMIT, ME, MINE_LIMIT, _delivered, _id, _list, _text, clean_item, clean_order,
                                 clean_person, find_item, find_order, find_person, item_deposit, linked_ids, mine_owner, picked_album)

ITEM_ACTIONS = {'save_item', 'add_items', 'delete_item', 'found', 'unlink'}   # 也可用于自己想要的（personId = ME）
FIELDS = {
    'save_person': {'person'}, 'delete_person': {'personId'},
    'new_order': {'customer', 'order', 'items'}, 'save_order': {'personId', 'order'},
    'delete_order': {'personId', 'orderId'},
    'save_item': {'personId', 'orderId', 'item'}, 'add_items': {'personId', 'orderId', 'items'},
    'delete_item': {'personId', 'itemId'},
    'found': {'personId', 'itemId', 'recordId'}, 'unlink': {'personId', 'itemId'},
}


def _dict(value): return value if isinstance(value, dict) else {}


def _new_item(raw, new_id, mine):
    item = clean_item({**_dict(raw), 'id': new_id()}, fresh=True)
    item.update(picked_album(raw))
    if mine: item.pop('deposit', None)   # 自己想要的没有定金
    return item


def _set_deposit(item, value):
    """改一张的定金（空 = 还没定）；已交付的已经抵扣，不再改。"""
    if item['status'] == 'delivered': return
    deposit = item_deposit(value)
    if deposit is None: item.pop('deposit', None)
    else: item['deposit'] = deposit


def _new_order(doc, data, new_id, created_at):
    """新委托：客户给 id 就加到这位客户名下；只给称呼时，同名客户沿用，否则新建。"""
    customer, raw, items = _dict(data['customer']), _dict(data['order']), _list(data['items'], '委托里的专辑')
    if not items: raise ValidationError('请至少填一张要找的专辑')
    if customer.get('id'): person = find_person(doc, customer['id'])
    else:
        name = _text(customer.get('name'), '称呼', 60, required=True)
        fresh_id = new_id()   # 沿用同名客户也占用一个编号，手机本机账本重放时后面的编号才对得上（D-074）
        person = next((p for p in doc['people'] if p['name'] == name), None)
        if person is None:
            person = clean_person({'id': fresh_id, 'name': name, 'createdAt': created_at}, fresh=True)
            doc['people'].append(person)
    if len(person['orders']) >= LIMIT: raise ValidationError('委托过多')
    order = clean_order({**raw, 'id': new_id(), 'createdAt': created_at}, fresh=True)
    order['items'] = [_new_item(i, new_id, False) for i in items]
    person['orders'].append(order)
    return f'新委托（{person["name"]}）'


def apply(doc, data, *, new_id, created_at):
    """按 action 修改 doc（已 clean 的副本），返回 (审计名, 涉及的新关联副本 id 或 None)。"""
    action = data.get('action')
    if action not in FIELDS or set(data) != FIELDS[action] | {'action', 'expectedRevision'}:
        raise ValidationError('预定操作或字段不正确')
    if action == 'new_order': return _new_order(doc, data, new_id, created_at), None
    if action == 'save_person':
        raw = _dict(data['person'])
        if raw.get('id'):
            find_person(doc, raw['id']).update(
                {k: v for k, v in clean_person(raw, fresh=True).items() if k in ('name', 'note')})
            return '修改客户', None
        doc['people'].append(clean_person({**raw, 'id': new_id(), 'createdAt': created_at}, fresh=True))
        return '新增客户', None
    mine = data['personId'] == ME and action in ITEM_ACTIONS
    person = mine_owner(doc) if mine else find_person(doc, data['personId'])
    limit = MINE_LIMIT if mine else LIMIT
    if action == 'delete_person':
        if any(_delivered(o) for o in person['orders']): raise ValidationError('已有交付记录，不能删除这位客户')
        doc['people'].remove(person)
        return '删除客户', None
    if action == 'save_order':
        raw = _dict(data['order'])
        order = find_order(person, raw.get('id'))
        fresh = clean_order({**raw, 'createdAt': order['createdAt']}, fresh=True)
        order.update({k: fresh[k] for k in ('due', 'note', 'deposit')} if not order.get('depositSaleId')
                     else {k: fresh[k] for k in ('due', 'note')})   # 已抵扣的定金不再改
        deposits = raw.get('deposits', {})   # 逐张定金 {条目 id: 金额或空}
        if not isinstance(deposits, dict) or len(deposits) > LIMIT: raise ValidationError('定金格式不正确')
        items = {i['id']: i for i in order['items']}
        for iid, value in deposits.items():
            if iid not in items: raise ValidationError('预定条目不存在，请刷新后重试')
            _set_deposit(items[iid], value)
        return '修改委托', None
    if action == 'delete_order':
        order = find_order(person, data['orderId'])
        if _delivered(order): raise ValidationError('这次委托已有交付记录，不能删除')
        person['orders'].remove(order)
        return '删除委托', None
    if action == 'add_items':
        order, items = find_order(person, data['orderId']), _list(data['items'], '委托里的专辑')
        if not items: raise ValidationError('请至少选一张专辑')
        if len(order['items']) + len(items) > limit: raise ValidationError('专辑过多')
        order['items'] += [_new_item(i, new_id, mine) for i in items]
        return f'新增{"想要的专辑" if mine else "预定条目"} {len(items)} 张', None
    if action == 'save_item':
        raw = _dict(data['item'])
        if raw.get('id'):
            _, old = find_item(person, raw['id'])
            fresh = clean_item(raw, fresh=True)
            old.update({k: fresh[k] for k in ('artist', 'title', 'requirement', 'note')})   # 专辑 id、封面不随编辑改
            if 'deposit' in raw and not mine: _set_deposit(old, raw['deposit'])
            return '修改预定条目', None
        order = find_order(person, data['orderId'])
        if len(order['items']) >= limit: raise ValidationError('专辑过多')
        order['items'].append(_new_item(raw, new_id, mine))
        return '新增预定条目', None
    order, item = find_item(person, data['itemId'])
    if action == 'delete_item':
        if item['status'] == 'delivered': raise ValidationError('已交付的条目不能删除')
        order['items'].remove(item)
        return '删除预定条目', None
    if action == 'unlink':
        if item['status'] != 'found': raise ValidationError('只有已找到的条目能取消关联')
        item['status'] = 'wanted'
        if item.get('recordId'): item['lastRecordId'] = item.pop('recordId')   # 再点「找到了」时先列出这张，方便找回
        return '取消预定关联', None
    # 找到了：recordId 为空 = 只记找到（点圆圈，2026-12-08 用户：不弹任何表单，之后再扫码）；有 = 关联库里这张。
    # 先只记找到的，之后入库 / 从库里选一张时再关联上
    record_id = None if data['recordId'] in (None, '') else _id(data['recordId'], '副本编号')
    if item['status'] == 'delivered' or item.get('recordId') or (item['status'] == 'found' and record_id is None):
        raise ValidationError('这条预定已经找到，请刷新后重试')
    if record_id is not None and record_id in linked_ids(doc): raise ValidationError('这张专辑已关联到其他预定')
    item['status'] = 'found'; item.pop('lastRecordId', None)
    if record_id is not None: item['recordId'] = record_id
    return ('想要的专辑已入手' if mine else '预定已找到'), record_id


def deliver(doc, person_id, record_ids, sale_id):
    """记录售出时：该客户名下已找到且在本单里的条目 → 已交付，抵扣这几张各自的定金；
    涉及的委托若还有旧版整次定金，在它第一次交付时一并抵扣。返回抵扣合计。"""
    person = find_person(doc, person_id)
    used, hit = Decimal('0'), False
    for order in person['orders']:
        hits = [i for i in order['items'] if i['status'] == 'found' and i.get('recordId') in record_ids]
        if not hits: continue
        hit = True
        for item in hits:
            item['status'] = 'delivered'; item['saleId'] = sale_id; used += Decimal(item.get('deposit') or '0')
        if not order.get('depositSaleId') and Decimal(order['deposit']) > 0:
            order['depositSaleId'] = sale_id; used += Decimal(order['deposit'])
    if not hit: raise ValidationError('这笔售出里没有这位客户已找到的专辑')
    return str(used.quantize(Decimal('0.01')))


def undeliver(doc, sale_id):
    """销售单撤销：本单交付的条目回到已找到，抵扣的定金回到未用。返回是否有改动。"""
    changed = False
    for order in (o for p in doc['people'] for o in p['orders']):
        for item in order['items']:
            if item['status'] == 'delivered' and item.get('saleId') == sale_id:
                item['status'] = 'found'; item.pop('saleId', None); changed = True
        if order.get('depositSaleId') == sale_id:
            order.pop('depositSaleId'); changed = True
    return changed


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


def find(doc, item_id):
    _id(item_id, '条目编号')
    for owner, order, item in entries(doc):
        if item['id'] == item_id: return owner, order, item
    raise ValidationError('委托里没有这条专辑，请重新查询')
