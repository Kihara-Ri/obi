"""Decimal accounting and input validation, independent of storage and HTTP.

Cost model: JPY purchases are valued at the ECB reference rate for the buy
date (auto-fetched, cached); an explicit actual-CNY amount still wins.
A record without price or without a rate has unknown cost (None, never 0).
"""
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP
from datetime import date
import re
import math
from urllib.parse import urlsplit
from vendor.album_data.errors import ValidationError as EngineValidationError, ConflictError as EngineConflictError
from vendor.album_data.contracts import clean_barcode as _engine_clean_barcode
from vendor.album_data.packaging import PACKAGING_ROLES, clean_packaging as _engine_clean_packaging

# 落盘后的封面引用（storage.stash_cover 生成）；data URL 仅限备份恢复等旧数据通道
COVER_URL_RE = re.compile(r'^/api/cover/[0-9a-f]{16}\.(jpg|png|webp)$')

STATUSES = ('overseas', 'transit', 'domestic', 'shipping', 'sold', 'trash')
MODULE_NAMES = ('acquisition', 'trading', 'circulation', 'showcase')
SHOWCASE_ID_RE = re.compile(r'^[0-9a-f]{32}$')


class ValidationError(EngineValidationError):
    pass


class ConflictError(ValidationError, EngineConflictError):
    """预期状态与当前不一致（其他端已修改）；路由层映射为 HTTP 409。"""


class NotFoundError(ValidationError):
    """要操作的记录不存在；HTTP 仍按 400 返回，MCP 报 not_found。"""


class ModuleDisabledError(ValidationError):
    """所需模块在设置里关着；HTTP 仍按 400 返回，MCP 报 module_off。"""


RELEASE_FIELDS = ('catalogNumber', 'barcode', 'label', 'country', 'releaseDate', 'packaging',
                  'edition', 'format', 'discCount', 'matrix', 'extras', 'observations', 'musicBrainzReleaseId',
                  'discogsReleaseId', 'deezerId', 'itunesId', 'ndlBibId', 'manualRelease', 'unofficial',
                  'regionCandidates', 'alternateReleaseIds', 'barcodeConfirmedByUser', 'countryOverride',
                  'pendingRelease', 'catalogKind')

# ISO 3166-1 alpha-2 and the catalog's Europe, Unknown, and Worldwide codes.
REGION_CODES = frozenset('''
AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ
CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR
GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP
KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT
MU MV MW MX MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW
SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA UG
UM US UY UZ VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW XE XU XW
'''.split())


def region_code(value):
    code = (value or '').strip().upper()
    return 'GB' if code == 'UK' else code if code in REGION_CODES else ''


# 介质（D-053）：录入时先选 CD / 黑胶 / 其他，发行版检索、确认与封面按所选介质过滤。
# 不单独存字段：副本的介质由发行资料的 format / media[].format 推出，没有资料按 CD。
MEDIA = ('cd', 'vinyl', 'other')
_VINYL = re.compile(r'vinyl|\blp\b|(?<![\d.])(7|10|12)\s*(″|"|”|inch|in\b|吋|寸)|黑胶|レコード|アナログ', re.I)
_DIGITAL = re.compile(r'\b(?:digital|file|mp3|flac|wav|download)\b', re.I)


def digital_release(info):
    if info.get('itunesId') or info.get('deezerId') or info.get('catalogKind') == 'digital':
        return True
    formats = [disc.get('format') for disc in info.get('media') or [] if isinstance(disc, dict)]
    formats = [f for f in formats if f] or (info.get('format') or '').split(' + ')
    return bool(formats and all(_DIGITAL.search(f) for f in formats))


def clean_medium(value, default='cd'):
    """查询可显式选择自动；缺省时沿用调用方的默认值。"""
    return value if value in (*MEDIA, 'auto') else default


def medium_of(text):
    """一段格式文字的介质：'cd' / 'vinyl' / 'other'；空文字返回 ''。SACD、Blu-spec CD 等都算 CD。"""
    text = str(text or '').strip()
    if not text: return ''
    if _VINYL.search(text): return 'vinyl'
    return 'cd' if 'cd' in text.casefold() else 'other'


def release_medium(info):
    """副本优先采用发行版的整体介质，其次采用第一项已知的碟片介质。"""
    info = info or {}
    formats = [info.get('format')] + [disc.get('format') for disc in info.get('media') or []
                                      if isinstance(disc, dict)]
    return next((kind for kind in map(medium_of, formats) if kind), '')


def medium_accepts(medium, formats):
    """发行版的各碟格式里有没有所选介质；自动和原有的「其他」查询均不限制格式。"""
    if medium in ('auto', 'other'): return True
    return any(medium_of(f) == medium for f in formats)


def clean_release_info(value):
    if not isinstance(value, dict): raise ValidationError('发行资料格式不正确')
    result = {}
    for key in RELEASE_FIELDS:
        text = value.get(key, '')
        if text is None: text = ''
        if not isinstance(text, str) or len(text) > 5000:
            raise ValidationError('发行资料应为文字，且每项不超过 5000 字')
        result[key] = text.strip()
    release_id = result['musicBrainzReleaseId']
    if release_id and not re.fullmatch(r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}', release_id):
        raise ValidationError('MusicBrainz 发行版本编号不正确')
    if result['discogsReleaseId'] and not re.fullmatch(r'[1-9][0-9]{0,9}', result['discogsReleaseId']):
        raise ValidationError('Discogs 发行版本编号不正确')
    if result['deezerId'] and not re.fullmatch(r'[1-9][0-9]{0,9}', result['deezerId']):
        raise ValidationError('Deezer 发行版本编号不正确')
    if result['itunesId'] and not re.fullmatch(r'[1-9][0-9]{0,11}', result['itunesId']):
        raise ValidationError('iTunes 发行版本编号不正确')
    if result['ndlBibId'] and not re.fullmatch(r'[0-9]{9,12}', result['ndlBibId']):
        raise ValidationError('国会图书馆书目编号不正确')
    if result['manualRelease'] not in ('', '1'): raise ValidationError('手动录入标记不正确')
    if result['unofficial'] not in ('', '1'): raise ValidationError('非官方发行标记不正确')
    if result['pendingRelease'] not in ('', '1') or result['catalogKind'] not in ('', 'digital'):
        raise ValidationError('发行版核对状态不正确')
    country_override = result['countryOverride']
    if country_override and not region_code(country_override):
        raise ValidationError('请选择有效的发行地区')
    result['countryOverride'] = region_code(country_override)
    if result['barcodeConfirmedByUser']:
        if result['barcodeConfirmedByUser'] != '1' or not result['ndlBibId'] or any(result[key] for key in
                ('musicBrainzReleaseId', 'discogsReleaseId', 'deezerId', 'itunesId', 'manualRelease', 'unofficial')):
            raise ValidationError('用户确认条码须绑定国会图书馆发行版')
        try:
            result['barcode'] = _engine_clean_barcode(result['barcode'])
        except EngineValidationError as error:
            raise ValidationError(str(error)) from None
        if not result['barcode']: raise ValidationError('请输入完整的条形码')
    if result['unofficial']:
        # 私版没有资料库条目：只能是手动录入，不能同时绑定 MusicBrainz / Discogs / Deezer / iTunes / NDL 版本
        if release_id or result['discogsReleaseId'] or result['deezerId'] or result['itunesId'] or result['ndlBibId']:
            raise ValidationError('非官方发行不能绑定资料库版本')
        result['manualRelease'] = '1'
    # 同版多地区（实物无法区分）：候选国家代码与其余候选 id，「 / 」分隔；必须绑定代表版本，发行国家留空。
    regions = [p.strip() for p in result['regionCandidates'].split('/') if p.strip()]
    alternates = [p.strip() for p in result['alternateReleaseIds'].split('/') if p.strip()]
    if regions or alternates:
        if not any(result[k] for k in ('musicBrainzReleaseId', 'discogsReleaseId', 'deezerId', 'itunesId', 'ndlBibId')):
            raise ValidationError('同版多地区须绑定一个资料库版本')
        if len(regions) > 30 or any(not re.fullmatch(r'[A-Za-z]{2}', code) for code in regions):
            raise ValidationError('候选地区格式不正确')
        if len(alternates) > 30 or any(not re.fullmatch(r'(?:(?:discogs|deezer|itunes|ndl)-)?[0-9a-f-]{1,40}', x) for x in alternates):
            raise ValidationError('同版其他条目格式不正确')
        result['regionCandidates'] = ' / '.join(code.upper() for code in regions)
        result['alternateReleaseIds'] = ' / '.join(alternates)
        result['country'] = ''
    tracks = value.get('tracklist', [])
    if not isinstance(tracks, list) or len(tracks) > 500 or any(not isinstance(t, str) or len(t) > 500 for t in tracks):
        raise ValidationError('曲目资料格式不正确')
    result['tracklist'] = [t.strip() for t in tracks if t.strip()]
    # Keep the actual MusicBrainz media hierarchy alongside legacy flat tracklist.
    # Unknown durations are omitted rather than represented as guessed zeroes.
    if 'media' in value:
        media = value['media']
        if not isinstance(media, list) or len(media) > 40:
            raise ValidationError('发行介质资料格式不正确')
        normalized, total = [], 0
        for i, disc in enumerate(media):
            if not isinstance(disc, dict): raise ValidationError('发行介质资料格式不正确')
            position = disc.get('position', i + 1)
            if type(position) is not int or not 1 <= position <= 99:
                raise ValidationError('发行介质编号不正确')
            fmt, title = disc.get('format', ''), disc.get('title', '')
            if not isinstance(fmt, str) or len(fmt) > 80 or not isinstance(title, str) or len(title) > 200:
                raise ValidationError('发行介质名称格式不正确')
            disc_tracks = disc.get('tracks', [])
            if not isinstance(disc_tracks, list) or total + len(disc_tracks) > 500:
                raise ValidationError('曲目数量超出限制')
            normalized_tracks = []
            for j, track in enumerate(disc_tracks):
                if not isinstance(track, dict): raise ValidationError('曲目资料格式不正确')
                number, name = track.get('position', j + 1), track.get('title', '')
                if type(number) is not int or not 1 <= number <= 999 or not isinstance(name, str) or len(name) > 500:
                    raise ValidationError('曲目资料格式不正确')
                if not name.strip(): continue
                row = {'position': number, 'title': name.strip()}
                label = track.get('number')
                if label is not None:
                    # 黑胶按面编号（A1、B2）；CD 的数字编号不存，由 position 表示
                    if not isinstance(label, str) or len(label.strip()) > 8: raise ValidationError('曲目资料格式不正确')
                    if label.strip(): row['number'] = label.strip()
                ms = track.get('lengthMs')
                if ms is not None:
                    if type(ms) is not int or not 0 <= ms <= 86400000:
                        raise ValidationError('曲目时长格式不正确')
                    row['lengthMs'] = ms
                normalized_tracks.append(row)
            total += len(disc_tracks)
            normalized.append({'position': position, 'format': fmt.strip(), 'title': title.strip(), 'tracks': normalized_tracks})
        result['media'] = normalized
    return result


def clean_modules(enabled):
    """内置模块的唯一配置契约；海外周转需要购入记录来追溯分摊成本。"""
    # 旧客户端、已保存配置与旧备份只有三个业务开关；新增展示能力默认关闭。
    if not isinstance(enabled, dict) or set(enabled) not in (set(MODULE_NAMES), set(MODULE_NAMES) - {'showcase'}):
        raise ValidationError('请提供完整的模块配置')
    if any(type(value) is not bool for value in enabled.values()):
        raise ValidationError('模块开关必须为布尔值')
    if enabled['circulation'] and not enabled['acquisition']:
        raise ValidationError('海外周转需要同时启用购入记录')
    return {k: enabled.get(k, False) for k in MODULE_NAMES}


def clean_start_page(value):
    if not isinstance(value, str) or value not in ('domestic', 'gallery'):
        raise ValidationError('首页必须为收藏或展示')
    return value


def clean_showcase_group(value):
    """展示组是有序的实物 ID 清单，不合并作品或要求外部艺人绑定。"""
    if not isinstance(value, dict) or set(value) != {'id', 'name', 'recordIds'}:
        raise ValidationError('展示组格式不正确')
    ident = value['id']
    if not isinstance(ident, str) or not SHOWCASE_ID_RE.fullmatch(ident):
        raise ValidationError('展示组编号不正确')
    name = value['name']
    if not isinstance(name, str) or not 1 <= len(name.strip()) <= 100:
        raise ValidationError('展示组名称应为 1–100 字')
    ids = value['recordIds']
    if not isinstance(ids, list) or len(ids) > 10000:
        raise ValidationError('展示组的副本清单不正确')
    if any(not isinstance(rid, str) or not SHOWCASE_ID_RE.fullmatch(rid) for rid in ids):
        raise ValidationError('展示组的副本编号不正确')
    if len(set(ids)) != len(ids):
        raise ValidationError('同一副本不能在展示组中重复')
    return {'id': ident, 'name': name.strip(), 'recordIds': list(ids)}


def clean_showcase_groups(value):
    """meta/备份的唯一展示组契约；允许历史清单含目前不存在的副本。"""
    if not isinstance(value, dict) or set(value) != {'revision', 'groups'}:
        raise ValidationError('展示组设置格式不正确')
    revision = value['revision']
    if type(revision) is not int or revision < 0:
        raise ValidationError('展示组版本不正确')
    if not isinstance(value['groups'], list) or len(value['groups']) > 1000:
        raise ValidationError('展示组清单不正确')
    groups = [clean_showcase_group(group) for group in value['groups']]
    if len({group['id'] for group in groups}) != len(groups):
        raise ValidationError('展示组编号重复')
    return {'revision': revision, 'groups': groups}


def clean_listing(data):
    if not isinstance(data, dict): raise ValidationError('上架资料格式不正确')
    channel = str(data.get('channel', '')).strip()
    url = str(data.get('url', '')).strip()
    if len(channel) > 100 or len(url) > 2000: raise ValidationError('上架资料过长')
    try:
        parsed = urlsplit(url)
        valid = parsed.scheme in ('http', 'https') and parsed.hostname and not parsed.username and not parsed.password
    except ValueError:
        valid = False
    if url and not valid: raise ValidationError('请填写 http 或 https 商品链接')
    return {'listingChannel': channel, 'listingUrl': url}


def clean_listing_details(data):
    if not isinstance(data, dict) or set(data) != {'mode', 'entries'} or data['mode'] not in ('list', 'edit'):
        raise ValidationError('上架资料格式不正确')
    entries = data['entries']
    if not isinstance(entries, list) or not entries:
        raise ValidationError('请先选择专辑')
    result = {}
    for entry in entries:
        if (not isinstance(entry, dict) or set(entry) != {'id', 'revision', 'channel', 'url'}
                or not all(isinstance(entry[k], str) for k in ('id', 'channel', 'url'))
                or not entry['id'] or type(entry['revision']) is not int or entry['revision'] < 0):
            raise ValidationError('上架资料格式不正确')
        if entry['id'] in result:
            raise ValidationError('上架副本重复')
        result[entry['id']] = (entry['revision'], clean_listing(entry))
    return data['mode'], result


def number(value, name='金额', optional=False):
    if value in ('', None):
        if optional: return None
        raise ValidationError(f'请填写{name}')
    try: n = Decimal(str(value))
    except (InvalidOperation, ValueError): raise ValidationError(f'{name}必须是数字')
    if not n.is_finite() or n < 0 or n > Decimal('1000000000'):
        raise ValidationError(f'{name}必须在 0 到 10 亿之间')
    return n


def money(value):
    return str(Decimal(value).quantize(Decimal('.01'), rounding=ROUND_HALF_UP))


def day(value, name='日期', optional=False):
    if not value and optional: return ''
    try: return date.fromisoformat(str(value)).isoformat()
    except (ValueError, TypeError): raise ValidationError(f'{name}格式应为 YYYY-MM-DD')


def clean_record(data):
    r = dict(data)
    r.pop('rateQuote', None)  # Read-only derived purchase quote, never accepted from an editor.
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
