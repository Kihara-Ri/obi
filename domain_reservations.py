"""预定：客户 › 委托 › 专辑。客户长期保留，时不时来一次新委托。

一份 meta 文档 `reservations-v1` = {revision, people:[客户]}；客户 = {id, name, note, createdAt, orders:[委托]}；
委托 = {id, createdAt, due, deposit, note, depositSaleId?, items:[条目]}；
条目 = {id, artist, title, requirement, note, status, recordId?, saleId?}。
status：wanted 待找 → found 已找到（关联库存副本 recordId）→ delivered 已交付（记在销售单 saleId 上）。
条目没有价格：买入价记在副本上，成交价在交付（记录售出）时逐张填写；每次委托的定金在它第一次交付时抵扣。
旧版（定金、约定日期、条目直接挂在人身上）读取时转成一次委托。条目 id 全局唯一，按 id 在客户名下查找。
本模块只做纯校验与查找；写操作（apply / deliver / undeliver）在 domain_reservation_ops.py，事务和审计在 storage.py。
"""
import re
from decimal import Decimal, InvalidOperation

from domain import ValidationError

KEY = 'reservations-v1'
ID_RE = re.compile(r'[0-9a-f]{32}')
STATUSES = ('wanted', 'found', 'delivered')
DATE_RE = re.compile(r'\d{4}-\d{2}-\d{2}')
LIMIT = 200   # 每位客户的委托数、每次委托的专辑数上限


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


def _list(value, label):
    if not isinstance(value, list) or len(value) > LIMIT: raise ValidationError(f'{label}过多')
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


def clean_order(raw, *, fresh=False):
    if not isinstance(raw, dict): raise ValidationError('委托格式不正确')
    order = {'id': _id(raw.get('id'), '委托编号'), 'createdAt': _text(raw.get('createdAt'), '创建时间', 40),
             'due': _due(raw.get('due')), 'deposit': _deposit(raw.get('deposit')), 'note': _text(raw.get('note'), '备注', 500)}
    if not fresh and raw.get('depositSaleId'): order['depositSaleId'] = _id(raw['depositSaleId'], '销售单编号')
    order['items'] = [] if fresh else [clean_item(i) for i in _list(raw.get('items', []), '委托里的专辑')]
    return order


def _legacy_orders(raw):
    """旧版：定金、约定日期、条目挂在人身上 → 一次委托（沿用人的 id 作委托 id）。"""
    items, due, deposit = raw.get('items') or [], raw.get('due'), raw.get('deposit')
    if not items and not due and _deposit(deposit) == '0.00': return []
    return [{'id': raw.get('id'), 'createdAt': raw.get('createdAt'), 'due': due, 'deposit': deposit, 'note': '',
             'depositSaleId': raw.get('depositSaleId'), 'items': items}]


def clean_person(raw, *, fresh=False):
    if not isinstance(raw, dict): raise ValidationError('客户格式不正确')
    person = {'id': _id(raw.get('id')), 'name': _text(raw.get('name'), '称呼', 60, required=True),
              'note': _text(raw.get('note'), '备注', 500), 'createdAt': _text(raw.get('createdAt'), '创建时间', 40)}
    orders = [] if fresh else raw['orders'] if 'orders' in raw else _legacy_orders(raw)
    person['orders'] = [clean_order(o) for o in _list(orders, '委托')]
    return person


def clean(doc):
    if not isinstance(doc, dict): raise ValidationError('预定单格式不正确')
    revision = doc.get('revision', 0)
    if type(revision) is not int or revision < 0: raise ValidationError('预定单版本不正确')
    people = doc.get('people', [])
    if not isinstance(people, list) or len(people) > 500: raise ValidationError('客户过多')
    return {'revision': revision, 'people': [clean_person(p) for p in people]}


def find_person(doc, pid):
    person = next((p for p in doc['people'] if p['id'] == pid), None)
    if person is None: raise ValidationError('客户不存在，请刷新后重试')
    return person


def find_order(person, oid):
    order = next((o for o in person['orders'] if o['id'] == oid), None)
    if order is None: raise ValidationError('委托不存在，请刷新后重试')
    return order


def find_item(person, iid):
    """返回 (委托, 条目)。"""
    for order in person['orders']:
        for item in order['items']:
            if item['id'] == iid: return order, item
    raise ValidationError('预定条目不存在，请刷新后重试')


def _delivered(order):
    return bool(order.get('depositSaleId')) or any(i['status'] == 'delivered' for i in order['items'])


def reserved_ids(doc):
    """已找到、尚未交付的副本 → 客户称呼；这些副本不能上架。"""
    return {i['recordId']: p['name'] for p in doc['people'] for o in p['orders'] for i in o['items']
            if i['status'] == 'found'}
