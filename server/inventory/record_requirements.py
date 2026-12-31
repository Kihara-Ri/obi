"""专辑保存的必填口径（2026-12-08 用户定案）：前端 `core/record-requirements.ts` 同一套规则。

前端只负责提前提示（底栏「还差」），这里在服务端把关，换个入口也存不进缺项数据：
- 新建：发行版（已绑定资料库版本，或待核对 / 未收录正式版 / 非官方三种手动类型之一）、
  介质、地区（具体国家或地区，「地区待核对」不算）、包装、侧标（只有日版或地区未定时必填）；启用购入记录时还有买入金额、日期、购买渠道。
- 编辑资料（/api/records/metadata）：资料部分同上，旧记录缺项也要补齐。
- 编辑买入信息（/api/records 带 id 且带买入字段）：买入金额、日期、购买渠道。
发货、售出、上架、导出改价、确认发行版这些只带部分字段的写入不在这里检查。
"""
import re

from domain import ValidationError, medium_of

IDENTITY_KEYS = ('musicBrainzReleaseId', 'discogsReleaseId', 'deezerId', 'itunesId', 'ndlBibId')
UNKNOWN_PACKAGING = ('', 'unknown', '[unknown]', '待核对', '不清楚')
OBI_CHOICES = ('带侧标', '无侧标', '原无侧标')
PURCHASE_KEYS = ('price', 'date', 'location', 'currency', 'fees', 'buyPostage', 'coupon')
NO_PHYSICAL = re.compile(r'\b(?:digital|file|mp3|flac|wav|download|unknown|unspecified|none)\b', re.I)


def _codes(text):
    return [part.strip().upper() for part in str(text or '').split('/') if part.strip()]


def physical_medium(info):
    """实物介质（与前端 core/medium.ts reportedMedium 一致）：取第一段写了格式的文字；数字 / 未知不算。"""
    info = info or {}
    discs = [d.get('format') for d in info.get('media') or [] if isinstance(d, dict)]
    text = str(info.get('format') or '').strip() or next((str(f).strip() for f in discs if str(f or '').strip()), '')
    kind = medium_of(text)
    return '' if kind == 'other' and NO_PHYSICAL.search(text) else kind


def release_settled(info):
    """发行版已确定：绑定了资料库版本，或明确选了一种手动类型。"""
    info = info or {}
    return any(info.get(k) for k in IDENTITY_KEYS) or any(
        info.get(k) == '1' for k in ('manualRelease', 'pendingRelease', 'unofficial'))


def digital_reference(info):
    return (info or {}).get('catalogKind') == 'digital'


def copy_region(info):
    """这张副本的地区代码；不知道返回 ''。人工选的优先，其次资料库（待核对 / 数字参考的资料库地区不算这张实物的）。"""
    info = info or {}
    override = str(info.get('countryOverride') or '').upper()
    if override: return '' if override == 'XU' else override
    if info.get('pendingRelease') == '1' or digital_reference(info): return ''
    country = str(info.get('country') or '').upper()
    if country: return '' if country == 'XU' else country
    known = [code for code in _codes(info.get('regionCandidates')) if code != 'XU']
    return '/'.join(known)


def packaging_known(record):
    spec = record.get('packaging') if isinstance(record.get('packaging'), dict) else {}
    if spec.get('structure') == 'unknown': return False
    version = str(record.get('version') or '').strip()
    if version == '待核对': return False
    catalog = str((record.get('releaseInfo') or {}).get('packaging') or '').strip()
    return any(text.casefold() not in UNKNOWN_PACKAGING for text in (version, catalog))


def obi_settled(record):
    """侧标已选，或地区已知且不可能是日版。没选的外版保持空值，不代写「无侧标」。"""
    regions = copy_region(record.get('releaseInfo')).split('/')
    return record.get('obi') in OBI_CHOICES or (regions != [''] and 'JP' not in regions)


def metadata_needs(record):
    """资料部分还缺的项（按表单从上到下的顺序）。"""
    info = record.get('releaseInfo') or {}
    needs = []
    if not release_settled(info): needs.append('发行版')
    if not physical_medium(info): needs.append('介质')
    if not str(record.get('title') or '').strip(): needs.append('专辑名')
    if not str(record.get('artist') or '').strip(): needs.append('艺人')
    if not copy_region(info): needs.append('地区')
    if not packaging_known(record): needs.append('包装')
    if not obi_settled(record): needs.append('侧标')
    return needs


def purchase_needs(record):
    needs = []
    if str(record.get('price') if record.get('price') is not None else '').strip() == '': needs.append('买入金额')
    if not str(record.get('date') or '').strip(): needs.append('买入日期')
    if not str(record.get('location') or '').strip(): needs.append('购买渠道')
    return needs


def require(needs):
    if needs: raise ValidationError('还差：' + '、'.join(needs))


def check_save(item, previous, modules, *, metadata_only=False):
    """按这次写入的种类检查；previous 是更新前的记录（新建为 None）。"""
    acquisition = modules is None or modules.get('acquisition', True)
    if previous is None:
        require(metadata_needs(item) + (purchase_needs(item) if acquisition else []))
        return
    merged = {**previous, **item}
    if metadata_only:
        require(metadata_needs(merged))
    elif acquisition and any(k in item for k in PURCHASE_KEYS):
        require(purchase_needs(merged))
