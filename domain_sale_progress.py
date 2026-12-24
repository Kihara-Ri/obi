"""售出单的收款与发货进度：定金、尾款、发货、归属客户与合并发货（2026-12-24）。

都是销售单上的可选字段，没有就是旧口径（款项由平台或当面结清、已经发出），旧单不迁移：
deposit 已收定金（人民币，含在成交价里）；due 约定付尾款的日期；balancePaid 收到尾款的日期；
awaitingShip 还没发货；shippedDate 发货日期；buyer {personId, name} 归属客户；shipGroup 合并发出的同一批。
委托交付的定金与客户仍以 reservation 为准，不在这里另记。成交价、到手与利润不受这些字段影响。
纯函数，事务与审计在 storage.py。
"""
from decimal import Decimal

from domain_accounting import allocate, set_sale_amount
from domain_common import ValidationError, day, money, number

FIELDS = ('deposit', 'due', 'balancePaid', 'awaitingShip', 'shippedDate', 'buyer')


def deposit(sale):
    return Decimal(sale.get('deposit') or (sale.get('reservation') or {}).get('deposit') or '0')


def owed(sale):
    """还没收到的尾款；没有定金或尾款已收 = 0。"""
    held = deposit(sale)
    return max(Decimal(0), Decimal(sale['gross']) - held) if held and not sale.get('balancePaid') else Decimal(0)


def customer(sale):
    return (sale.get('buyer') or sale.get('reservation') or {}).get('personId')


def _put(sale, key, value):
    if value: sale[key] = value
    else: sale.pop(key, None)


def set_terms(sale, data, find_name):
    """按给出的字段修改；没给的不动。find_name(客户 id) 返回称呼，客户不存在时报错。"""
    if 'awaitingShip' in data and type(data['awaitingShip']) is not bool: raise ValidationError('发货状态不正确')
    if sale.get('reservation') and (data.get('deposit') or data.get('buyer')):
        raise ValidationError('委托交付的定金和客户以委托为准')
    if 'deposit' in data and not sale.get('reservation'):
        amount = Decimal(money(number(data['deposit'] or 0, '定金')))
        if amount and (sale.get('currency') or 'CNY') != 'CNY': raise ValidationError('日元交易暂不支持记定金')
        if amount > Decimal(sale['gross']): raise ValidationError('定金不能超过成交价')
        _put(sale, 'deposit', money(amount) if amount else None)
    if 'due' in data: _put(sale, 'due', day(data['due'], '尾款日期', optional=True))
    if 'balancePaid' in data: _put(sale, 'balancePaid', day(data['balancePaid'], '收到尾款日期', optional=True))
    if not deposit(sale): sale.pop('due', None); sale.pop('balancePaid', None)
    if 'buyer' in data and not sale.get('reservation'):
        pid = data['buyer']
        _put(sale, 'buyer', {'personId': pid, 'name': find_name(pid)} if pid else None)
    if data.get('awaitingShip') is True:
        sale['awaitingShip'] = True
        sale.pop('shippedDate', None); sale.pop('shipGroup', None)
    elif data.get('awaitingShip') is False:
        shipped = day(data.get('shippedDate'), '发货日期', optional=True)
        if sale.get('awaitingShip') and not shipped: raise ValidationError('请填写发货日期')
        if shipped and shipped != sale.get('shippedDate'):
            _shipped(sale, shipped)
            sale.pop('shipGroup', None)
        sale.pop('awaitingShip', None)


def _shipped(sale, date):
    if date < sale['date']: raise ValidationError('发货日期不能早于售出日期')
    sale['shippedDate'] = date
    sale.pop('awaitingShip', None)


def pay_balance(sale, date):
    if not owed(sale): raise ValidationError('这笔交易没有待收的尾款')
    date = day(date, '收到尾款日期')
    if date < sale['date']: raise ValidationError('收到尾款的日期不能早于售出日期')
    sale['balancePaid'] = date


def ship(sales, date, postage, group):
    """一起发出：各单记同一发货日；给了运费就作为整个包裹的运费，按张数分到各单（替换原来的寄出运费）。"""
    if not sales or len({s['id'] for s in sales}) != len(sales): raise ValidationError('请选择要发货的交易')
    if any(s['status'] != 'shipping' or not s.get('awaitingShip') for s in sales):
        raise ValidationError('其中有交易不是待发货，请刷新后重试')
    if len(sales) > 1 and (len({customer(s) for s in sales}) != 1 or not customer(sales[0])):
        raise ValidationError('只有同一位客户的交易能合并发货')
    date = day(date, '发货日期')
    for sale in sales: _shipped(sale, date)
    if postage not in (None, ''):
        total = number(postage, '寄出运费')
        if any((s.get('currency') or 'CNY') != 'CNY' for s in sales):
            raise ValidationError('日元交易的运费请在「修改费用」里填写')
        for sale, share in zip(sales, allocate(total, [len(s['items']) for s in sales])):
            set_sale_amount(sale, 'postage', Decimal(share), Decimal(share))
    for sale in sales: _put(sale, 'shipGroup', group if len(sales) > 1 else None)


def settle(sale, date):
    """确认收货即到账：平台核实的收货可能早于在这里登记发货。"""
    if owed(sale): sale['balancePaid'] = date
    sale.pop('awaitingShip', None)


def check(sale):
    """改价后与恢复备份时核对这些字段。"""
    if 'deposit' in sale and number(sale['deposit'], '定金') > Decimal(str(sale['gross'])):
        raise ValidationError('定金不能超过成交价')
    for key in ('due', 'balancePaid', 'shippedDate'): day(sale.get(key), '备份的销售日期', optional=True)
    if type(sale.get('awaitingShip', False)) is not bool or not isinstance(sale.get('shipGroup', ''), str):
        raise ValidationError('备份的发货状态无效')
    buyer = sale.get('buyer', {'personId': '', 'name': ''})
    if not isinstance(buyer, dict) or any(not isinstance(buyer.get(k), str) for k in ('personId', 'name')):
        raise ValidationError('备份的销售客户无效')
