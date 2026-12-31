"""委托条目上的金额：价格、定金、寄出运费与包装的预估。全部人民币、字符串；没有字段 = 没填。

价格留空 = 按全款（价格就是定金），只有定金占一部分的专辑才填价格（2026-12-31 用户定案）。
利润只在各端显示时算，服务端不存；成交价仍在交付（记录售出）时入账。
"""
from decimal import Decimal, InvalidOperation

from domain_common import ValidationError

FIELDS = {'price': '价格', 'deposit': '定金', 'postage': '寄出运费', 'packing': '包装费'}


def amount(value, label):
    if value in (None, ''): return '0.00'
    try: parsed = Decimal(str(value)).quantize(Decimal('0.01'))
    except (InvalidOperation, ValueError): raise ValidationError(f'{label}不是有效金额')
    if not parsed.is_finite() or parsed < 0 or parsed > Decimal('10000000'):
        raise ValidationError(f'{label}不是有效金额')
    return str(parsed)


def item_money(raw):
    """条目里填了的金额。"""
    return {key: amount(raw[key], label) for key, label in FIELDS.items() if raw.get(key) not in (None, '')}


def set_money(item, values):
    """按 values 里出现的键改一张的金额（空 = 去掉）；没出现的键保持原样，旧版客户端不会抹掉新字段。
    已交付的已经入账，不再改。"""
    if item['status'] == 'delivered': return
    for key, label in FIELDS.items():
        if key not in values: continue
        if values[key] in (None, ''): item.pop(key, None)
        else: item[key] = amount(values[key], label)
    check(item)


def check(item):
    if 'price' in item and Decimal(item.get('deposit') or '0') > Decimal(item['price']):
        raise ValidationError('定金不能超过价格')
