"""Discogs 发行版检索：MusicBrainz 未收录某个条码 / 唱片编号时的备用来源（仅标准库）。
发行版详情是公开接口；检索（database/search）必须带个人访问令牌，令牌在「设置 · 高级」里填（server/discogs_settings），
没有令牌时 `searchable` 为假，查询不列入 Discogs（不再每次报「暂时不可用」），选用 Discogs 候选的详情照常可取。

候选与 `ReleaseCatalog.catalog` 同形，id 为 `discogs-<数字>`；同样只做精确标识匹配，不按标题猜版本。
公开接口每分钟约 25 次，客户端串行并间隔 2.5 秒，限流后进入冷却。"""
import json
import re
import threading
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, Request, build_opener

from domain import ValidationError, clean_release_info, medium_accepts, medium_of
from .catalog_numbers import catalog_number_key, catalog_number_keys, catalog_number_queries

API_HOST = 'api.discogs.com'
USER_AGENT = 'Obi/2.4 (personal CD catalog; local instance)'
IDENT = re.compile(r'discogs-([1-9][0-9]{0,9})')
COUNTRIES = {'Japan': 'JP', 'USA': 'US', 'UK': 'GB', 'Germany': 'DE', 'France': 'FR', 'Canada': 'CA',
             'Australia': 'AU', 'Netherlands': 'NL', 'Italy': 'IT', 'Spain': 'ES', 'Korea': 'KR',
             'South Korea': 'KR', 'China': 'CN', 'Taiwan': 'TW', 'Hong Kong': 'HK', 'Europe': 'XE'}


def _format_name(f):
    """Discogs 格式 → 显示名：黑胶带上尺寸（12" Vinyl），其余用原名（CD、Cassette）。"""
    name = str(f.get('name') or '')
    if name == 'Vinyl':
        size = next((d for d in f.get('descriptions') or [] if d in ('7"', '10"', '12"')), '')
        return f'{size} Vinyl'.strip()
    return name


class _NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def _digits(value): return re.sub(r'\D', '', str(value or ''))


def _artist(name):
    """Discogs 用 “Name (2)” 区分同名艺人、用 “Name*” 标署名变体，显示时都去掉。"""
    return re.sub(r'\s*\(\d+\)$', '', str(name or '').strip().rstrip('*').strip())


# Discogs 的 CD 格式描述 / 备注 → 前端认得的包装名（与 MusicBrainz 同口径）。只收明确对应的词，认不出就留空让人选。
PACKAGING_TERMS = (('digibook', 'Digibook'), ('digipak', 'Digipak'), ('digipack', 'Digipak'),
                   ('slim jewel case', 'Slim Jewel Case'), ('slimline jewel case', 'Slim Jewel Case'),
                   ('super jewel box', 'Jewel Case'), ('jewel case', 'Jewel Case'),
                   ('card sleeve', 'Card Sleeve'), ('cardboard sleeve', 'Card Sleeve'), ('paper sleeve', 'Card Sleeve'),
                   ('gatefold', 'Gatefold Cover'))


def _packaging(formats):
    words = {str(w).strip().lower() for f in formats if isinstance(f, dict)
             for w in [*(f.get('descriptions') or []), f.get('text') or ''] if isinstance(w, str)}
    return next((name for term, name in PACKAGING_TERMS if term in words), '')


def _seconds(text):
    match = re.fullmatch(r'(\d{1,3}):(\d{2})', str(text or '').strip())
    return (int(match[1]) * 60 + int(match[2])) * 1000 if match else None


class DiscogsCatalog:
    def __init__(self, opener=None, clock=time.monotonic, sleep=time.sleep, interval=2.5, timeout=10.0, token=None):
        self._lock = threading.Lock()
        self.token, self.username = (token or '').strip(), ''
        self.user_agent = USER_AGENT
        self._opener = opener or build_opener(_NoRedirect())
        self._clock, self._sleep, self.interval, self.timeout = clock, sleep, interval, timeout
        self._last = float('-inf'); self._cooldown_until = float('-inf')
        self.cache = {}

    @property
    def opener(self): return self._opener

    def set_token(self, token):
        """设置里换了令牌：立即生效，清掉旧的检索缓存与限流冷却。"""
        with self._lock:
            self.token = (token or '').strip()
            self.cache.clear(); self._cooldown_until = float('-inf')

    @property
    def searchable(self):
        """检索接口要令牌；没有令牌就不参与条码 / 编号查询。"""
        return bool(self.token)

    def _get(self, path, params=None):
        url = f'https://{API_HOST}/' + path + ('?' + urlencode(params) if params else '')
        with self._lock:
            now = self._clock()
            if self._cooldown_until > now: raise ValidationError('Discogs 限流冷却中，请稍后重试')
            wait = self.interval - (now - self._last)
            if wait > 0: self._sleep(wait)
            self._last = self._clock()
        try:
            headers = {'User-Agent': USER_AGENT, 'Accept': 'application/json'}
            if self.token: headers['Authorization'] = f'Discogs token={self.token}'
            with self._opener.open(Request(url, headers=headers),
                                   timeout=self.timeout) as response:
                body = response.read(2 * 1024 * 1024 + 1)
            if len(body) > 2 * 1024 * 1024: raise ValidationError('Discogs 响应过大')
            data = json.loads(body)
        except HTTPError as exc:
            if exc.code == 429:
                with self._lock: self._cooldown_until = self._clock() + 30
                raise ValidationError('Discogs 限流，请约 30 秒后重试') from None
            if exc.code == 401: raise ValidationError('Discogs 访问令牌无效或未设置') from None
            raise ValidationError('Discogs 暂时不可用' if exc.code != 404 else 'Discogs 没有这一条目') from None
        except (URLError, TimeoutError, OSError):
            raise ValidationError('无法连接 Discogs 或请求超时') from None
        except (ValueError, UnicodeError):
            raise ValidationError('Discogs 没有返回有效数据') from None
        if not isinstance(data, dict): raise ValidationError('Discogs 没有返回有效数据')
        return data

    def search(self, barcode='', catno='', medium='cd'):
        """按条码或唱片编号精确检索所选介质（D-053）；返回与 MusicBrainz 同形的候选，不做标题猜测。"""
        if not (barcode or catno): return []
        field = 'barcode' if barcode else 'catno'
        queries = (barcode,) if barcode else catalog_number_queries(catno)
        key = field, queries, medium
        if key in self.cache: return self.cache[key]
        for query in queries:
            out = self._search(field, query, barcode, catno, medium)
            if out: break
        if len(self.cache) >= 100: self.cache.clear()
        self.cache[key] = out
        return out

    def _search(self, field, query, barcode, catno, medium):
        params = {'type': 'release', 'per_page': 15}
        params[field] = query
        wanted = catalog_number_key(catno)
        out = []
        for item in self._get('database/search', params).get('results', []):
            if not isinstance(item, dict) or type(item.get('id')) is not int or item.get('type') != 'release': continue
            formats = [str(f) for f in item.get('format', []) if isinstance(f, str)]
            if not medium_accepts(medium, formats): continue
            codes = item.get('barcode') if isinstance(item.get('barcode'), list) else []
            matched = (bool(barcode) and any(_digits(c) == _digits(barcode) for c in codes)) if barcode \
                else wanted in catalog_number_keys(item.get('catno'))
            if not matched: continue
            artist, _, title = str(item.get('title', '')).partition(' - ')
            labels = list(dict.fromkeys(str(x) for x in item.get('label', []) if isinstance(x, str)))
            info = clean_release_info({
                'catalogNumber': str(item.get('catno') or ''),
                'barcode': next((_digits(c) for c in codes if _digits(c) == _digits(barcode)), '') if barcode else
                           next((_digits(c) for c in codes if _digits(c)), ''),
                'label': labels[0] if labels else '', 'country': COUNTRIES.get(str(item.get('country', '')), str(item.get('country', ''))),
                'releaseDate': str(item.get('year') or ''), 'edition': ', '.join(
                    str(f) for f in item.get('format', []) if f in ('Limited Edition', 'Reissue', 'Remastered', 'Promo')),
                'format': next((f for f in formats if medium_of(f) == medium), formats[0] if formats else ''),
                'discCount': str(item.get('format_quantity') or ''),
                'discogsReleaseId': str(item['id'])})
            out.append({'id': f"discogs-{item['id']}", 'source': 'discogs', 'title': (title or artist).strip(),
                        'artist': _artist(artist) if title else '', 'releaseInfo': info, 'identifierMatch': True,
                        'url': 'https://www.discogs.com/release/' + str(item['id'])})
        return out

    def release_details(self, ident):
        match = IDENT.fullmatch(ident) if isinstance(ident, str) else None
        if not match: raise ValidationError('发行版本编号不正确')
        data = self._get('releases/' + match[1])
        # 介质核对在 ReleaseCatalog.release_details（按所选介质）；这里如实给出格式
        names = [_format_name(f) for f in data.get('formats', []) if isinstance(f, dict) and f.get('name')]
        labels = [l for l in data.get('labels', []) if isinstance(l, dict)]
        codes = [_digits(i.get('value')) for i in data.get('identifiers', [])
                 if isinstance(i, dict) and i.get('type') == 'Barcode' and _digits(i.get('value'))]
        discs, tracks = {}, []
        for track in data.get('tracklist', []):
            if not isinstance(track, dict) or track.get('type_', 'track') != 'track' or not str(track.get('title', '')).strip(): continue
            raw = str(track.get('position', '')).strip()
            pos = re.match(r'(?:CD)?(\d+)[-.](\d+)$', raw, re.I)
            side = re.fullmatch(r'([A-Z])(\d{0,3})', raw)   # 黑胶按面编号：A1、B2、C（一面一首）；A/B 面是第 1 张，C/D 面第 2 张
            disc = int(pos[1]) if pos else (ord(side[1]) - 65) // 2 + 1 if side else 1
            number = int(pos[2]) if pos else len(discs.get(disc, [])) + 1
            row = {'position': number, 'title': str(track['title'])[:500]}
            if side: row['number'] = raw
            if (ms := _seconds(track.get('duration'))) is not None: row['lengthMs'] = ms
            discs.setdefault(disc, []).append(row)
            if len(tracks) < 500: tracks.append(f"{disc}-{number} {row['title']}"[:500])
        quantity = next((int(f['qty']) for f in data.get('formats', []) if isinstance(f, dict) and str(f.get('qty', '')).isdigit()), 1)
        descriptions = [d for f in data.get('formats', []) if isinstance(f, dict) for d in f.get('descriptions', []) if isinstance(d, str)]
        info = clean_release_info({
            'catalogNumber': ' / '.join(dict.fromkeys(str(l['catno']) for l in labels if l.get('catno') and l['catno'] != 'none')),
            'barcode': codes[0] if codes else '', 'label': ' / '.join(dict.fromkeys(str(l['name']) for l in labels if l.get('name'))),
            'country': COUNTRIES.get(str(data.get('country', '')), str(data.get('country', ''))),
            'releaseDate': str(data.get('released') or data.get('year') or ''),
            'edition': ', '.join(d for d in descriptions if d in ('Limited Edition', 'Reissue', 'Remastered', 'Promo')),
            'packaging': _packaging(data.get('formats', [])),
            'format': ' + '.join(dict.fromkeys(names)), 'discCount': str(max(quantity, len(discs) or 1)), 'tracklist': tracks,
            'media': [{'position': n, 'format': names[0] if names else '', 'title': '', 'tracks': rows} for n, rows in sorted(discs.items())],
            'discogsReleaseId': match[1]})
        # This is evidence for verification. The copy keeps its observed barcode.
        return {**info, 'barcodes': list(dict.fromkeys(codes))}
