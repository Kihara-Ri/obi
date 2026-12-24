"""发行资料、地区、介质和曲目校验。"""
import re

from domain_common import ValidationError, EngineValidationError
from vendor.album_data.contracts import clean_barcode as _engine_clean_barcode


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
