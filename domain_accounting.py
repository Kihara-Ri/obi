"""采购成本、运输批次与销售分摊。缺失成本始终保留为 None。"""
from decimal import Decimal

from domain_common import ValidationError, money, number


def cost(r, rate=None):
    """RMB cost as Decimal, or None when unknown.

    rate: CNY per 100 JPY for the buy date (str/Decimal), from RateService.
    """
    fees = Decimal(r.get('fees') or 0)
    if r.get('actual') not in ('', None): base = Decimal(r['actual'])
    elif r.get('price') in ('', None): return None
    else:
        # 实付 = 买入金额 + 买入运费 − 优惠（同币种），再按买入日汇率折算
        paid = Decimal(r['price']) + Decimal(r.get('buyPostage') or 0) - Decimal(r.get('coupon') or 0)
        if r['currency'] == 'CNY': base = paid
        elif rate in ('', None): return None
        else: base = paid * Decimal(rate) / 100
    return Decimal(money(base + fees))


def allocate(total, weights):
    """Round each share down; distribute remaining cents deterministically."""
    total = Decimal(money(total))
    if not weights: raise ValidationError('请选择专辑')
    weights = [Decimal(w) for w in weights]
    if sum(weights) <= 0: weights = [Decimal(1)] * len(weights)
    cents = int(total * 100)
    raw = [Decimal(cents) * w / sum(weights) for w in weights]
    parts = [int(n) for n in raw]
    order = sorted(range(len(raw)), key=lambda i: raw[i]-parts[i], reverse=True)
    for i in order[:cents-sum(parts)]: parts[i] += 1
    return [money(Decimal(n)/100) for n in parts]


# 运输批次与副本编号（2026-12-10 用户）：唱片运回国内由家里人按批次整箱存放，发货时按编号找。
# 批次号 = 发货日期 YYMMDD，同一天第二批起加 B、C…（不用 I、O，免得和 1、0 认混）；编号 = 批次号-批内序号（两位起）。
# 编号只增不减：移出包裹或撤销运输的编号作废，不再分给别的唱片；改发货日期保留批内尾号，原批次号只留给原包裹。
BATCH_SUFFIXES = ('', *'BCDEFGHJKLMNPQRSTUVWXYZ')


def batch_code(date_text, taken):
    base = date_text[2:4] + date_text[5:7] + date_text[8:10]
    for suffix in BATCH_SUFFIXES:
        if base + suffix not in taken: return base + suffix
    raise ValidationError('同一天的运输批次太多')


def copy_label(batch, n):
    return f'{batch}-{n:02d}'


def label_order(records):
    """批内按艺人、专辑名排序编号，打印出来的标签和包裹里的顺序一致，好贴。"""
    return sorted(records, key=lambda r: (str(r.get('artist', '')).casefold(), str(r.get('title', '')).casefold()))


def ship_share(item):
    """包裹某张已计入成本的运输分摊：运费、打包费和关税各自的人民币份额。"""
    return Decimal(item.get('fee') or 0) + Decimal(item.get('packing') or 0) + Decimal(item.get('duty') or 0)


def sale_prices(prices, ids):
    """逐件成交价（原币）：{recordId: 金额}，必须恰好覆盖本单每张；None 表示沿用总价平摊。"""
    if prices is None: return None
    if not isinstance(prices, dict) or set(prices) != set(ids):
        raise ValidationError('请为每张专辑填写成交价')
    return [number(prices[i], '成交价') for i in ids]


def set_sale_amount(sale, key, original, cny, weights=None):
    """写入销售单一项金额及逐件分摊：weights 为逐件成交价，缺省按张数平摊；
    人民币与日元原币各自分摊，尾差由 allocate 保证合计等于整单金额。"""
    items = sale['items']
    weights = weights or [1] * len(items)
    sale[key] = money(cny)
    shares = allocate(cny, weights)
    jpy = sale.get('currency') == 'JPY'
    originals = allocate(original, weights) if jpy else shares
    if jpy: sale[key + 'Original'] = money(original)
    for item, share, share0 in zip(items, shares, originals):
        item[key] = share
        if jpy: item[key + 'Original'] = share0


def set_return_postage(sale, value):
    """退货时自己承担的寄回运费（人民币）：记在销售单并按件均分，0 时去掉（2026-11-21）。"""
    for obj in (sale, *sale['items']): obj.pop('returnPostage', None)
    if not value: return
    sale['returnPostage'] = money(value)
    for item, share in zip(sale['items'], allocate(value, [1] * len(sale['items']))): item['returnPostage'] = share
