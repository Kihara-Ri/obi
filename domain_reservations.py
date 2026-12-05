"""预定单：谁预定了哪些专辑、找到与交付进度。

一份 meta 文档 `reservations-v1` = {revision, people:[人]}；人 = {id, name, due, deposit, note, createdAt,
depositSaleId?, items:[条目]}；条目 = {id, artist, title, requirement, note, status, recordId?, saleId?}。
status：wanted 待找 → found 已找到（关联库存副本 recordId）→ delivered 已交付（记在销售单 saleId 上）。
预定条目没有价格：买入价记在副本上，成交价在交付（记录售出）时逐张填写；定金在第一次交付时抵扣。
本模块只做纯校验与变换，事务、副本存在性和审计在 storage.py。
"""
import re
from decimal import Decimal, InvalidOperation

from domain import ValidationError

KEY = 'reservations-v1'
ID_RE = re.compile(r'[0-9a-f]{32}')
STATUSES = ('wanted', 'found', 'delivered')
DATE_RE = re.compile(r'\d{4}-\d{2}-\d{2}')


def empty():
    return {'revision': 0, 'people': []}


def _text(value, label, limit, required=False):
    if value is None: value = ''
    if not isinstance(value, str) or len(value) > limit: raise ValidationError(f'{label}无效或过长')
    value = value.strip()
    if required and not value: raise ValidationError(f'请填写{label}')
    return value


def _id(value, label='预定编号'):
    if not isinstance(value, str) or not ID_RE.fullmatch(value): raise ValidationError(f'{label}不正确')
    return value


def _deposit(value):
    if value in (None, ''): return '0.00'
    try: amount = Decimal(str(value)).quantize(Decimal('0.01'))
    except (InvalidOperation, ValueError): raise ValidationError('定金不是有效金额')
    if not amount.is_finite() or amount < 0 or amount > Decimal('10000000'): raise ValidationError('定金不是有效金额')
    return str(amount)


def _due(value):
    value = _text(value, '约定日期', 10)
    if value and not DATE_RE.fullmatch(value): raise ValidationError('约定日期格式不正确')
    return value


def clean_item(raw, *, fresh=False):
    if not isinstance(raw, dict): raise ValidationError('预定条目格式不正确')
    title = _text(raw.get('title'), '专辑名', 200)
    artist = _text(raw.get('artist'), '艺人', 200)
    if not title and not artist: raise ValidationError('请至少填写专辑名或艺人')
    item = {'id': _id(raw.get('id'), '条目编号'), 'artist': artist, 'title': title,
            'requirement': _text(raw.get('requirement'), '版本要求', 200),
            'note': _text(raw.get('note'), '备注', 500), 'status': 'wanted'}
    if fresh: return item
    status = raw.get('status', 'wanted')
    if status not in STATUSES: raise ValidationError('预定条目状态不正确')
    item['status'] = status
    if status != 'wanted': item['recordId'] = _id(raw.get('recordId'), '副本编号')
    if status == 'delivered': item['saleId'] = _id(raw.get('saleId'), '销售单编号')
    return item


def clean_person(raw, *, fresh=False):
    if not isinstance(raw, dict): raise ValidationError('预定人格式不正确')
    person = {'id': _id(raw.get('id')), 'name': _text(raw.get('name'), '称呼', 60, required=True),
              'due': _due(raw.get('due')), 'deposit': _deposit(raw.get('deposit')),
              'note': _text(raw.get('note'), '备注', 500),
              'createdAt': _text(raw.get('createdAt'), '创建时间', 40)}
    if not fresh and raw.get('depositSaleId'): person['depositSaleId'] = _id(raw['depositSaleId'], '销售单编号')
    items = [] if fresh else raw.get('items', [])
    if not isinstance(items, list) or len(items) > 200: raise ValidationError('预定条目过多')
    person['items'] = [clean_item(i) for i in items]
    return person


def clean(doc):
    if not isinstance(doc, dict): raise ValidationError('预定单格式不正确')
    revision = doc.get('revision', 0)
    if type(revision) is not int or revision < 0: raise ValidationError('预定单版本不正确')
    people = doc.get('people', [])
    if not isinstance(people, list) or len(people) > 500: raise ValidationError('预定人过多')
    return {'revision': revision, 'people': [clean_person(p) for p in people]}


def find_person(doc, pid):
    person = next((p for p in doc['people'] if p['id'] == pid), None)
    if person is None: raise ValidationError('预定人不存在，请刷新后重试')
    return person


def find_item(person, iid):
    item = next((i for i in person['items'] if i['id'] == iid), None)
    if item is None: raise ValidationError('预定条目不存在，请刷新后重试')
    return item


def reserved_ids(doc):
    """已找到、尚未交付的副本 → 预定人称呼；这些副本不能上架。"""
    return {i['recordId']: p['name'] for p in doc['people'] for i in p['items'] if i['status'] == 'found'}


FIELDS = {
    'save_person': {'person'}, 'delete_person': {'personId'},
    'save_item': {'personId', 'item'}, 'delete_item': {'personId', 'itemId'},
    'found': {'personId', 'itemId', 'recordId'}, 'unlink': {'personId', 'itemId'},
}


def apply(doc, data, *, new_id, created_at):
    """按 action 修改 doc（已 clean 的副本），返回 (审计名, 涉及的新关联副本 id 或 None)。"""
    action = data.get('action')
    if action not in FIELDS or set(data) != FIELDS[action] | {'action', 'expectedRevision'}:
        raise ValidationError('预定操作或字段不正确')
    people = doc['people']
    if action == 'save_person':
        raw = data['person'] if isinstance(data['person'], dict) else {}
        if raw.get('id'):
            old = find_person(doc, raw['id'])
            old.update({k: v for k, v in clean_person({**raw, 'createdAt': old['createdAt']}, fresh=True).items()
                        if k != 'items'})
            return '修改预定人', None
        people.append(clean_person({**raw, 'id': new_id(), 'createdAt': created_at}, fresh=True))
        return '新增预定人', None
    person = find_person(doc, data['personId'])
    if action == 'delete_person':
        if any(i['status'] == 'delivered' for i in person['items']) or person.get('depositSaleId'):
            raise ValidationError('已有交付记录，不能删除这位预定人')
        people.remove(person)
        return '删除预定人', None
    if action == 'save_item':
        raw = data['item'] if isinstance(data['item'], dict) else {}
        if raw.get('id'):
            old = find_item(person, raw['id'])
            fresh = clean_item(raw, fresh=True)
            old.update({k: fresh[k] for k in ('artist', 'title', 'requirement', 'note')})
            return '修改预定条目', None
        if len(person['items']) >= 200: raise ValidationError('预定条目过多')
        person['items'].append(clean_item({**raw, 'id': new_id()}, fresh=True))
        return '新增预定条目', None
    item = find_item(person, data['itemId'])
    if action == 'delete_item':
        if item['status'] == 'delivered': raise ValidationError('已交付的条目不能删除')
        person['items'].remove(item)
        return '删除预定条目', None
    if action == 'unlink':
        if item['status'] != 'found': raise ValidationError('只有已找到的条目能取消关联')
        item['status'] = 'wanted'; item.pop('recordId', None)
        return '取消预定关联', None
    record_id = _id(data['recordId'], '副本编号')
    if item['status'] != 'wanted': raise ValidationError('这条预定已经找到，请刷新后重试')
    if record_id in reserved_ids(doc): raise ValidationError('这张专辑已关联到其他预定')
    item['status'] = 'found'; item['recordId'] = record_id
    return '预定已找到', record_id


def deliver(doc, person_id, record_ids, sale_id):
    """记录售出时：该人名下已找到且在本单里的条目 → 已交付；第一次交付时抵扣定金。返回是否抵扣。"""
    person = find_person(doc, person_id)
    hits = [i for i in person['items'] if i['status'] == 'found' and i['recordId'] in record_ids]
    if not hits: raise ValidationError('这笔售出里没有这位预定人已找到的专辑')
    for item in hits: item['status'] = 'delivered'; item['saleId'] = sale_id
    first = not person.get('depositSaleId') and Decimal(person['deposit']) > 0
    if first: person['depositSaleId'] = sale_id
    return first


def undeliver(doc, sale_id):
    """销售单撤销：本单交付的条目回到已找到，抵扣的定金回到未用。返回是否有改动。"""
    changed = False
    for person in doc['people']:
        for item in person['items']:
            if item['status'] == 'delivered' and item.get('saleId') == sale_id:
                item['status'] = 'found'; item.pop('saleId', None); changed = True
        if person.get('depositSaleId') == sale_id:
            person.pop('depositSaleId'); changed = True
    return changed
