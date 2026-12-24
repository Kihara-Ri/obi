"""艺人和作品归一化、证据预算及缓存期限。"""
import re
import unicodedata
from domain import ValidationError
from musicbrainz import is_uuid


PROFILE_TTL = 7 * 86400      # 艺人资料 / 目录页缓存有效期
ROUND_TTL = 3600             # 刷新轮次时效；过期后分页请求 409，重新开始
MISS_TTL = 3600              # 名称未命中缓存
AMBIGUOUS_TTL = 600          # 同名候选解析结果缓存：后台预取的成果，打开时直接呈现
ARTWORK_TTL = 30 * 86400     # 封面成功缓存
ARTWORK_MISS_TTL = 86400     # 来源无图负缓存
FAIL_SUPPRESS = 60           # 临时失败请求抑制（内存）
RESOLVE_BUDGET = 35.0        # 证据核对总预算（秒，含节流等候）
MAX_TITLE_PROBES = 2         # 每次解析最多使用的去重本地标题
SEARCH_LIMIT = 10
PAGE_LIMIT = 100

HOLDING_STATUSES = ('domestic', 'overseas', 'transit')


class SourceUnavailableError(Exception):
    """来源暂时不可用且无可用缓存；路由层映射为 503。"""


def strict_key(name):
    """严格名称核对：NFKC + casefold + 首尾与连续空白归一；不删除标点。"""
    return re.sub(r'\s+', ' ', unicodedata.normalize('NFKC', str(name)).strip().casefold())


def category_of(primary, secondary):
    """每项作品只进一个主分类；原始次类型继续随条目保留。"""
    sec = {str(s).casefold() for s in secondary or []}
    if 'compilation' in sec: return 'compilation'
    if 'live' in sec: return 'live'
    if sec: return 'other'
    return {'album': 'album', 'ep': 'ep', 'single': 'single'}.get(str(primary or '').casefold(), 'other')


def normalize_artist(a):
    span = a.get('life-span') or {}
    ended = span.get('ended')
    return {
        'mbid': a['id'],
        'name': str(a.get('name', '')),
        'aliases': [str(al.get('name')) for al in a.get('aliases', []) if isinstance(al, dict) and al.get('name')],
        'type': a.get('type') or None,
        'area': (a.get('area') or {}).get('name') or None,
        'lifeSpan': {'begin': span.get('begin') or None, 'end': span.get('end') or None,
                     'ended': ended if isinstance(ended, bool) else None},
        'genres': [str(g.get('name')) for g in a.get('genres', []) if isinstance(g, dict) and g.get('name')],
        'disambiguation': a.get('disambiguation') or None,
        'sourceUrl': 'https://musicbrainz.org/artist/' + a['id'],
    }


def normalize_work(g):
    gid = g.get('id')
    if not is_uuid(gid): return None
    secondary = sorted({str(s) for s in g.get('secondary-types', []) if s})
    primary = g.get('primary-type') or None
    credit = [c for c in g.get('artist-credit', []) if isinstance(c, dict)]
    return {
        'mbid': gid,
        'title': str(g.get('title', '')),
        'firstReleaseDate': g.get('first-release-date') or None,
        'primaryType': primary,
        'secondaryTypes': secondary,
        'category': category_of(primary, secondary),
        'artistMbids': [c['artist']['id'] for c in credit
                        if isinstance(c.get('artist'), dict) and is_uuid(c['artist'].get('id'))],
        'sourceUrl': 'https://musicbrainz.org/release-group/' + gid,
    }


def work_sort_key(w):
    # 完整目录按日期升序；缺日期放末尾，同日按标题、MBID 稳定排序。
    return (w.get('firstReleaseDate') or '9999-12-31', str(w.get('title', '')).casefold(), w['mbid'])


def _image_ext(data):
    if data.startswith(b'\xff\xd8\xff'): return 'jpg', 'image/jpeg'
    if data.startswith(b'\x89PNG\r\n\x1a\n'): return 'png', 'image/png'
    if data.startswith(b'RIFF') and data[8:12] == b'WEBP': return 'webp', 'image/webp'
    raise ValidationError('返回的文件不是受支持的封面图片')
