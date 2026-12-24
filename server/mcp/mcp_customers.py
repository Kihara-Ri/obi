"""客户、委托与条目的维护。命令与界面相同，预览时先在副本上试算，规则只在 domain_reservation_ops。"""
from copy import deepcopy

import domain_reservations as reservations
from domain import ConflictError, ValidationError
from domain_reservation_ops import apply
from . import mcp_ledger_reads as reads
from server.operations.operation_refs import fields

LABELS = {'edit_person': '修改客户', 'delete_person': '删除客户', 'edit_order': '修改委托', 'delete_order': '删除委托',
          'edit_item': '修改条目', 'delete_item': '删除条目'}


def command(store, a):
    doc = reads.reservations(store)
    if doc['revision'] != a['revision']:
        raise ConflictError('委托已变更')
    if 'action' not in a:
        return basic(doc, a)
    op, pid = a['action'], a.get('personId')
    base = ['action', 'revision', 'personId']
    mine = pid == reservations.ME and op.endswith('_item')
    needs = {'edit_order': ['orderId'], 'delete_order': ['orderId'], 'edit_item': ['itemId'], 'delete_item': ['itemId']}
    edits = {'edit_person': ['name', 'note'], 'edit_order': ['due', 'note'], 'edit_item': ['artist', 'title', 'requirement', 'note']}
    allowed = edits.get(op, [])
    fields(a, base + needs.get(op, []), allowed)
    changes = {k: a[k] for k in allowed if k in a}
    if allowed and not changes:
        raise ValidationError('请提供要修改的字段')
    person = reservations.mine_owner(doc) if mine else reservations.find_person(doc, pid)
    if op == 'edit_person':
        if any(p['id'] != pid and p['name'].strip() == changes.get('name', '').strip() for p in doc['people']):
            raise ValidationError('已有同名客户，请核对')
        before = reads.pick(person, 'name note')
        data = dict(action='save_person', person={**reads.pick(person, 'id name note'), **changes})
    elif op == 'delete_person':
        before = dict(name=person['name'], orders=len(person['orders']), items=sum(len(o['items']) for o in person['orders']))
        data = dict(action='delete_person', personId=pid)
    elif op in ('edit_order', 'delete_order'):
        order = reservations.find_order(person, a['orderId'])
        before = dict(reads.pick(order, 'due note deposit createdAt'), items=[reads.pick(i, 'artist title status') for i in order['items']])
        data = (dict(action='delete_order', personId=pid, orderId=order['id']) if op == 'delete_order' else
                dict(action='save_order', personId=pid, order={**reads.pick(order, 'id due note deposit'), **changes}))
    else:
        order, item = reservations.find_item(person, a['itemId'])
        before = reads.pick(item, 'artist title requirement note status deposit')
        data = (dict(action='delete_item', personId=pid, itemId=item['id']) if op == 'delete_item' else
                dict(action='save_item', personId=pid, orderId=order['id'],
                     item={**reads.pick(item, 'id artist title requirement note'), **changes}))
    data['expectedRevision'] = doc['revision']
    apply(deepcopy(doc), data, new_id=lambda: '0' * 32, created_at='')   # 已交付不能删等规则在预览时就报出
    return data, dict(action=LABELS[op], targets=[dict(before, customer=person['name'])], after=changes)


def basic(doc, a):
    """不带 action 的两种原有写法：新增客户、改一张的定金。"""
    base = dict(expectedRevision=doc['revision'])
    if 'name' in a:
        fields(a, ['name', 'revision'])
        if any(p['name'].strip() == a['name'].strip() for p in doc['people']):
            raise ValidationError('已有同名客户，请核对')
        return dict(base, action='save_person', person={'name': a['name']}), a
    fields(a, ['personId', 'orderId', 'revision', 'itemId', 'deposit'])
    person = reservations.find_person(doc, a['personId'])
    order = reservations.find_order(person, a['orderId'])
    item = next((i for i in order['items'] if i['id'] == a['itemId'] and i['status'] != 'delivered'), None)
    if item is None:
        raise ValidationError('请选择这次委托中未交付的条目')
    data = reads.pick(order, 'id due note deposit')
    request = dict(base, action='save_order', personId=person['id'], order=dict(data, deposits={a['itemId']: a['deposit']}))
    return request, dict(a, targets=[dict(reads.pick(item, 'artist title'), name=person['name'])])
