"""实物副本录入、黑胶品相和包装校验。"""
import re
from decimal import Decimal

from domain_common import ValidationError, EngineValidationError, day, money, number
from domain_release import clean_release_info, release_medium
from vendor.album_data.packaging import PACKAGING_ROLES, clean_packaging as _engine_clean_packaging

# 落盘后的封面引用（storage.stash_cover 生成）；data URL 仅限备份恢复等旧数据通道
COVER_URL_RE = re.compile(r'^/api/cover/[0-9a-f]{16}\.(jpg|png|webp)$')

STATUSES = ('overseas', 'transit', 'domestic', 'shipping', 'sold', 'trash')


def clean_record(data):
    r = dict(data)
    r.pop('rateQuote', None)  # Read-only derived purchase quote, never accepted from an editor.
    if 'stockLot' in r:
        lot = str(r['stockLot']).lower()
        if not re.fullmatch(r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}', lot):
            raise ValidationError('同款库存标识无效')
        r['stockLot'] = lot
    r.pop('label', None)  # 副本编号只在打包运输时生成（storage.ship），编辑表单不能写
    for k in ('title','artist'):
        r[k] = str(r.get(k,'')).strip()
        if not r[k]: raise ValidationError(f'请填写{"专辑名" if k == "title" else "艺人"}')
        if len(r[k]) > 500: raise ValidationError('名称过长')
    r['date'] = day(r.get('date'), '买入日期', optional=True)
    r['currency'] = 'CNY' if r.get('currency') == 'RMB' else r.get('currency','JPY')
    if r['currency'] not in ('CNY','JPY'): raise ValidationError('买入币种应为日元或人民币')
    price = number(r.get('price'), '买入金额', optional=True)
    r['price'] = money(price) if price is not None else ''
    # 买入运费与优惠（2026-12-05）：与买入金额同一币种；旧记录没有这两项，按 0。
    for k, name in (('buyPostage', '买入运费'), ('coupon', '优惠')):
        n = number(r.get(k) or 0, name, optional=True)
        r[k] = money(n) if n else '0.00'
    if r['price'] == '' and (Decimal(r['buyPostage']) or Decimal(r['coupon'])):
        raise ValidationError('填写了买入运费或优惠，请同时填写买入金额')
    if r['price'] != '' and Decimal(r['coupon']) > Decimal(r['price']) + Decimal(r['buyPostage']):
        raise ValidationError('优惠不能超过买入金额加买入运费')
    fees = number(r.get('fees',0), '额外买入费用', optional=True)
    r['fees'] = money(fees) if fees is not None else '0.00'
    actual = number(r.get('actual'), '实际人民币支出', optional=True)
    r['actual'] = money(actual) if actual is not None else ''
    if r['actual'] != '': r['rate'] = ''
    if r['currency'] == 'CNY': r['actual'] = ''
    # 对外售价（2026-12-08 用户）：导出清单时个别专辑手动定的价，覆盖「对外成本 + 利润」自动算的价；空 = 自动算，不存这一项。
    if 'askPrice' in r:
        ask = number(r['askPrice'], '对外售价', optional=True)
        if ask is None: r.pop('askPrice')
        else: r['askPrice'] = money(ask)
    r.pop('rate', None)
    r.pop('rateSource', None)
    r.pop('listed', None)  # 普通专辑保存不写上架标记与资料，由上架事务处理
    r.pop('listingChannel', None)
    r.pop('listingUrl', None)
    r.pop('listingOrder', None)
    r.pop('xianyuItemId', None)
    for k in ('listingDescription', 'listingDraft', 'listingPreparation'):
        r.pop(k, None)
    for k in ('location','note','noteAlbum','tradeNote','version','pressing','obi','condition','tag','storage','releaseYear','rawRemark'):
        r[k] = str(r.get(k,'')).strip()
        if len(r[k]) > 50000: raise ValidationError('备注过长')
    cover = str(r.get('cover',''))
    if cover.startswith('data:image/') and len(cover) > 3000000: raise ValidationError('封面数据过大')
    if cover and not (COVER_URL_RE.match(cover) or cover.startswith(
            ('data:image/jpeg;base64,','data:image/png;base64,','data:image/webp;base64,'))):
        raise ValidationError('封面数据不正确')
    r['cover'] = cover
    if 'releaseInfo' in r: r['releaseInfo'] = clean_release_info(r['releaseInfo'])
    if 'vinyl' in r:
        vinyl = clean_vinyl(r['vinyl'])
        if vinyl and release_medium(r.get('releaseInfo')) not in ('', 'vinyl'):
            raise ValidationError('只有黑胶副本可以填写黑胶规格与品相')
        if vinyl: r['vinyl'] = vinyl
        else: r.pop('vinyl', None)
    if 'packaging' in r:
        packaging = clean_packaging(r['packaging'])
        if packaging: r['packaging'] = packaging
        else: r.pop('packaging', None)
    return r


GRADES = ('M', 'NM', 'VG+', 'VG', 'G')
VINYL_CHOICES = {'size': ('7', '10', '12'), 'speed': ('33', '45', '78'), 'mediaGrade': GRADES, 'sleeveGrade': GRADES}


def clean_vinyl(value):
    """黑胶副本的规格与品相（D-055）：尺寸、转速、彩胶、唱片 / 封套分级，全部可选；空值不写。"""
    if value in (None, {}): return None
    if not isinstance(value, dict) or set(value) - {*VINYL_CHOICES, 'color'}:
        raise ValidationError('黑胶规格格式不正确')
    result = {}
    for key, choices in VINYL_CHOICES.items():
        text = value.get(key)
        if text in (None, ''): continue
        if text not in choices: raise ValidationError('黑胶规格取值不正确')
        result[key] = text
    color = value.get('color')
    if color not in (None, ''):
        if not isinstance(color, str) or len(color.strip()) > 40: raise ValidationError('彩胶颜色应为 40 字以内的文字')
        if color.strip(): result['color'] = color.strip()
    return result or None


def clean_packaging(value):
    """Record API compatibility; physical package validation belongs to the engine."""
    try: return _engine_clean_packaging(value)
    except EngineValidationError as exc: raise ValidationError(str(exc)) from None


def validate_packaging_photos(record):
    photos = record.get('packaging', {}).get('photos', {})
    if photos and any(n >= record.get('photoCount', 0) for n in photos.values()):
        raise ValidationError('包装贴图引用的实物照片不存在')
