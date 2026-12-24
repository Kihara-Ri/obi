"""预定：自己想要的专辑（mine）+ 客户 › 委托 › 专辑。客户长期保留，时不时来一次新委托。

一份 meta 文档 `reservations-v1` = {revision, mine:[条目], people:[客户]}；客户 = {id, name, note, createdAt, orders:[委托]}；
委托 = {id, createdAt, due, deposit, note, depositSaleId?, items:[条目]}；
条目 = {id, artist, title, requirement, note, status, via?, deposit?, albumId?, source?, year?, cover?, recordId?, saleId?, lastRecordId?（待找时：上次取消关联的副本）}。
条目通常从专辑搜索里选（只确认是哪张专辑，不确认版本；版本等买到后扫条码定），搜不到时手动填专辑名、艺人。
status：wanted 待找 → found 已找到（关联库存副本 recordId；2026-12-08 起可先只记找到、没有 recordId，之后再扫码入库关联）
→ delivered 已交付（记在销售单 saleId 上）。
自己想要的条目只有 wanted → found（已入手，关联入库的副本）；不挡上架、不交付。写操作用 personId = ME 指向它。
条目没有价格：买入价记在副本上，成交价在交付（记录售出）时逐张填写。
定金按张记（2026-12-07）：条目的 deposit 是这张收的定金，没有这个字段 = 还没定（价格未定的专辑先空着）；
这张交付时抵扣，交付后不能再改，撤销交付随之回到未抵扣。委托上的 deposit 是旧版「整次委托一笔定金」，
仍计入合计，在这次委托第一次交付时抵扣（depositSaleId）；新委托不再填它。自己想要的条目没有定金。
旧版（定金、约定日期、条目直接挂在人身上）读取时转成一次委托。条目 id 全局唯一，按 id 在客户名下查找。
本模块只做纯校验与查找；写操作（apply / deliver / undeliver）在 domain_reservation_ops.py，事务和审计在 storage.py。
"""
import re
from decimal import Decimal, InvalidOperation

from domain_common import ValidationError

KEY = 'reservations-v1'
ID_RE = re.compile(r'[0-9a-f]{32}')
STATUSES = ('wanted', 'found', 'delivered')
DATE_RE = re.compile(r'\d{4}-\d{2}-\d{2}')
LIMIT = 200   # 每位客户的委托数、每次委托的专辑数上限
MINE_LIMIT = 1000   # 自己想要的条目上限（含已入手）
ME = 'me'   # 写操作里指向自己想要清单的 personId


def empty():
    return {'revision': 0, 'mine': [], 'people': []}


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


def item_deposit(value):
    """条目定金：空 = 还没定（返回 None），否则同 _deposit。"""
    return None if value in (None, '') else _deposit(value)


def _due(value):
    value = _text(value, '约定日期', 10)
    if value and not DATE_RE.fullmatch(value): raise ValidationError('约定日期格式不正确')
    return value


def _list(value, label):
    if not isinstance(value, list) or len(value) > LIMIT: raise ValidationError(f'{label}过多')
    return value


def _album(raw):
    """从专辑搜索里选的：专辑 id（MusicBrainz release group / Discogs master）、来源、年份、封面地址。手动填写的没有。"""
    source = raw.get('source') or ''
    if source not in ('', 'musicbrainz', 'discogs'): raise ValidationError('专辑来源不正确')
    cover = _text(raw.get('cover'), '封面地址', 500)
    if cover and not cover.startswith('https://'): raise ValidationError('封面地址不正确')
    album = {'albumId': _text(raw.get('albumId'), '专辑编号', 64), 'source': source,
             'year': _text(raw.get('year'), '年份', 10), 'cover': cover}
    return {k: v for k, v in album.items() if v}

def picked_album(raw):
    """Validate new selections without rewriting legacy rows on read or edit."""
    from covers import artwork_url
    album = _album(raw)
    if not album: return {}
    gid = album.get('albumId', '')
    if album.get('source') == 'musicbrainz' and re.fullmatch(r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}', gid):
        caa = f'https://coverartarchive.org/release-group/{gid}/front-250'
        album.setdefault('cover', caa)
        if 'coverartarchive.org' in album['cover'] and album['cover'] != caa:
            raise ValidationError('专辑封面与编号不一致')
    elif album.get('source') != 'discogs' or not re.fullmatch(r'discogs-m[1-9][0-9]{0,9}', gid):
        raise ValidationError('专辑编号与来源不一致')
    if album.get('cover'): artwork_url(album['cover'])
    if album.get('year') and not re.fullmatch('[0-9]{4}', album['year']):
        raise ValidationError('专辑年份不正确')
    return album


def clean_item(raw, *, fresh=False):
    if not isinstance(raw, dict): raise ValidationError('预定条目格式不正确')
    title = _text(raw.get('title'), '专辑名', 200)
    artist = _text(raw.get('artist'), '艺人', 200)
    if not title and not artist: raise ValidationError('请至少填写专辑名或艺人')
    item = {'id': _id(raw.get('id'), '条目编号'), 'artist': artist, 'title': title,
            'requirement': _text(raw.get('requirement'), '版本要求', 200),
            'note': _text(raw.get('note'), '备注', 500), 'status': 'wanted', **_album(raw)}
    via = _text(raw.get('via'), '来源', 80)   # 经 MCP 加入的条目记下调用方（如「MCP · ChatGPT」），委托页显示小标签
    if via: item['via'] = via
    deposit = item_deposit(raw.get('deposit'))
    if deposit is not None: item['deposit'] = deposit
    if fresh: return item
    status = raw.get('status', 'wanted')
    if status not in STATUSES: raise ValidationError('预定条目状态不正确')
    item['status'] = status
    if status == 'delivered' or (status == 'found' and raw.get('recordId')): item['recordId'] = _id(raw.get('recordId'), '副本编号')
    if status == 'wanted' and raw.get('lastRecordId'): item['lastRecordId'] = _id(raw['lastRecordId'], '副本编号')   # 取消关联前的那张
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
    mine = doc.get('mine', [])
    if not isinstance(mine, list) or len(mine) > MINE_LIMIT: raise ValidationError('想要的专辑过多')
    mine = [{k: v for k, v in clean_item(i).items() if k != 'deposit'} for i in mine]
    if any(i['status'] == 'delivered' for i in mine): raise ValidationError('想要的专辑状态不正确')
    return {'revision': revision, 'mine': mine, 'people': [clean_person(p) for p in people]}


def mine_owner(doc):
    """把自己想要的清单包成「一位客户、一次委托」的样子，条目操作（增删改、找到、取消）与客户共用。"""
    return {'id': ME, 'name': '我', 'orders': [{'id': ME, 'items': doc['mine']}]}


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


def linked_ids(doc):
    """已关联到任何条目（含自己想要的）的副本 id。"""
    return {i['recordId'] for i in doc['mine'] if i.get('recordId')} | {
        i['recordId'] for p in doc['people'] for o in p['orders'] for i in o['items'] if i.get('recordId')}


def reserved_ids(doc):
    """已找到、尚未交付的副本 → 客户称呼；这些副本不能上架。"""
    return {i['recordId']: p['name'] for p in doc['people'] for o in p['orders'] for i in o['items']
            if i['status'] == 'found' and i.get('recordId')}
