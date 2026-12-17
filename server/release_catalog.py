"""MusicBrainz 发行版目录：按条码 / 唱片编号检索所选介质（CD / 黑胶 / 其他，D-053）的发行版本，读取发行版详情；运行时仅使用标准库。

照片识别与视觉模型已移除（数字实体的生成交给 Album Engine 项目）。"""
import json
import re
import threading
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, build_opener, HTTPRedirectHandler

from domain import ValidationError, clean_release_info, medium_accepts
from .catalog_numbers import catalog_number_key, catalog_number_queries


def barcode_twin(digits):
    """同一个码的另一种写法：13 位且首位是 0 → 去掉 0 的 12 位 UPC-A；12 位 → 补 0 的 13 位 EAN；其余没有。"""
    if len(digits) == 13 and digits[0] == '0': return digits[1:]
    if len(digits) == 12: return '0' + digits
    return ''


def display_release_title(value):
    """MusicBrainz uses square brackets for editorially supplied release titles."""
    title = str(value or '').strip()
    if len(title) > 2 and title[0] == '[' and title[-1] == ']' and '[' not in title[1:-1] and ']' not in title[1:-1]:
        return title[1:-1].strip()
    return title


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def read_json(url, timeout=35):
    headers = {'User-Agent':'Obi/1.0 (personal CD catalog)', 'Accept':'application/json'}
    try:
        with build_opener(NoRedirect()).open(Request(url, None, headers), timeout=timeout) as response:
            body = response.read(2 * 1024 * 1024 + 1)
        if len(body) > 2 * 1024 * 1024: raise ValidationError('服务响应过大')
        return json.loads(body)
    except HTTPError as exc:
        labels = {429:'服务限流，请稍后重试'}
        raise ValidationError(labels.get(exc.code, f'服务返回 HTTP {exc.code}')) from None
    except (URLError, TimeoutError, OSError):
        raise ValidationError('无法连接服务或请求超时，请检查网络后重试') from None
    except (ValueError, UnicodeError):
        raise ValidationError('服务没有返回有效 JSON') from None


class ReleaseCatalog:
    def __init__(self, mb=None, discogs=None, deezer=None, itunes=None, ndl=None):
        self.mb = mb
        self.discogs = discogs   # 编号备用来源
        self.deezer = deezer     # 条码来源（日本 CD 的 JAN 与数字版 UPC 同码）
        self.itunes = itunes     # 条码来源（日本动画 / 特摄角色盘常只在 Apple Music）
        self.ndl = ndl           # 编号来源：国会图书馆缴存的日本实体 CD（无条码）
        self.catalog_lock = threading.Lock(); self.catalog_at = 0; self.catalog_cache = {}
        self.release_cache = {}

    def _mb_json(self, url):
        """MusicBrainz 查询走全应用共用客户端（统一节流与冷却）；未注入时保留旧行为。
        调用方必须已持有 catalog_lock（旧路径的计时缓存也由它守护），这里不得重复加锁。"""
        if self.mb is not None:
            from musicbrainz import BadSource as MBBadSource, SourceUnavailable as MBUnavailable
            from musicbrainz import RateLimited
            try:
                # 限流（429/503）通常几秒就过去：最多等 3 次、总计约 12 秒自动重试，免得用户手动重来
                for attempt in range(3):
                    try:
                        return self.mb.get_url(url)
                    except RateLimited:
                        wait = self.mb.cooldown_remaining()
                        if attempt == 2 or not 0 < wait <= 6: raise
                        time.sleep(wait + 0.2)
            except RateLimited as exc:
                raise ValidationError('发行资料库（MusicBrainz）正忙，已自动重试仍未成功，请稍等一会儿再查') from exc
            except MBUnavailable as exc:
                raise ValidationError('发行资料库暂时不可用，请稍后重试') from exc
            except MBBadSource as exc:
                raise ValidationError('发行资料库返回了无效数据') from exc
        time.sleep(max(0, 1.1 - (time.monotonic() - self.catalog_at)))
        self.catalog_at = time.monotonic()
        return read_json(url)

    @staticmethod
    def candidate(r, barcode='', catno='', medium='cd'):
        """MusicBrainz release JSON → 候选（没有所选介质或编号异常返回 None）。"""
        if not re.fullmatch(r'[0-9a-f-]{36}', str(r.get('id',''))): return None
        media = r.get('media',[])
        formats = [str(m['format']) for m in media if m.get('format')]
        if not medium_accepts(medium, formats): return None
        labels = r.get('label-info',[])
        numbers = [l.get('catalog-number','') for l in labels if l.get('catalog-number')]
        digits = lambda s: re.sub(r'\D','',s)
        # UPC-A（12 位）与补零后的 EAN-13 是同一个码：比较时去掉前导零
        code = lambda s: digits(s).lstrip('0')
        wanted = catalog_number_key(catno)
        number_matches = bool(wanted and any(wanted == catalog_number_key(n) for n in numbers))
        matched = bool(barcode and code(barcode) and code(barcode)==code(r.get('barcode','')) or number_matches)
        if barcode and catno:
            matched = code(barcode)==code(r.get('barcode','')) and number_matches
        ri = clean_release_info({'catalogNumber':' / '.join(numbers), 'barcode':r.get('barcode',''),
            'label':' / '.join(l.get('label',{}).get('name','') for l in labels if l.get('label')),
            'country':r.get('country',''), 'releaseDate':'' if re.fullmatch(r'[0-]*', str(r.get('date') or '')) else r.get('date',''), 'edition':r.get('disambiguation',''),
            'packaging': r.get('packaging') or '', 'format': ' + '.join(formats), 'discCount':str(len(media)) if media else ''})
        return {'id':r['id'],'title':display_release_title(r.get('title','')),
            'artist':''.join(a.get('name','') + a.get('joinphrase','') for a in r.get('artist-credit',[]) if isinstance(a,dict)),
            'releaseInfo':ri,'identifierMatch':matched,'url':'https://musicbrainz.org/release/' + r['id']}

    def catalog(self, fields, medium='cd'):
        info = fields['releaseInfo']; barcode = info.get('barcode',''); catno = info.get('catalogNumber','')
        quote = lambda s:'"' + re.sub(r'([\\"+\-!():^\[\]{}~*?|&/])',r'\\\1',s) + '"'
        if barcode:
            # MusicBrainz 按登记原样索引：美国盘常登记为 12 位 UPC-A，扫到的却是补零的 13 位 EAN（反之亦然），两种写法都查
            digits = re.sub(r'\D', '', barcode)
            twin = barcode_twin(digits)
            query = 'barcode:' + (f'({quote(digits)} OR {quote(twin)})' if twin else quote(barcode))
        elif catno:
            terms = tuple(map(quote, catalog_number_queries(catno)))
            query = 'catno:' + (terms[0] if len(terms) == 1 else '(' + ' OR '.join(terms) + ')')
        elif fields['title'] and fields['artist']: query = 'release:' + quote(fields['title']) + ' AND artist:' + quote(fields['artist'])
        else: return []
        key = (query, medium)
        with self.catalog_lock:
            if key in self.catalog_cache: return self.catalog_cache[key]
            data = self._mb_json('https://musicbrainz.org/ws/2/release/?' + urlencode({'query':query,'fmt':'json','limit':15}))
            candidates = [c for c in (self.candidate(r, barcode, catno, medium) for r in data.get('releases',[])) if c]
            result = sorted(candidates,key=lambda r:r['identifierMatch'],reverse=True)[:15]
            if len(self.catalog_cache)>=200: self.catalog_cache.clear()
            self.catalog_cache[key] = result
            return result

    def backups(self, barcode='', catno='', medium='cd'):
        """MusicBrainz 之外要同时查的来源：[(来源名, 无参检索函数)]，由 catalog_queries.lookup_sources 并发执行。
        条码查 Discogs、Deezer、iTunes：它们都按登记原样精确索引，12 位 UPC-A 与补零的 13 位 EAN 查不到对方，
        所以原样查不到时再用另一种写法查一次（扫码枪 / 手机常把美国盘的 UPC-A 读成补零的 EAN-13）。
        编号查 Discogs、NDL（Deezer / iTunes 没有编号索引，NDL 不登记条码）。未配置的来源不列出。
        Deezer / iTunes 是数字版目录，NDL 在这里提供 CD 资料；自动与查 CD 时保留这些来源。"""
        include_cd_sources = medium in ('cd', 'auto')
        # Discogs 检索要访问令牌（DISCOGS_TOKEN）；没配就不查，免得每次都记成「没连上」、把「查不到」误报成「暂时不可用」
        discogs = self.discogs if getattr(self.discogs, 'searchable', True) else None
        if barcode:
            forms = [f for f in (barcode, barcode_twin(re.sub(r'\D', '', barcode))) if f]
            def first_hit(client):
                for form in forms:
                    found = client.search(barcode=form, medium=medium) if client is self.discogs else client.search(barcode=form)
                    if found: return found
                return []
            chain = [('discogs', discogs)] + ([('deezer', self.deezer), ('itunes', self.itunes)] if include_cd_sources else [])
            return [(name, lambda c=client: first_hit(c)) for name, client in chain if client]
        if catno:
            jobs = [('discogs', lambda: discogs.search(catno=catno, medium=medium))] if discogs else []
            if include_cd_sources and self.ndl: jobs.append(('ndl', lambda: self.ndl.search(catno=catno)))
            return jobs
        return []

    def release_details(self, ident, medium=None):
        """发行版详情；带 medium 时核对这一版有没有所选介质（选用候选时），不带则只取资料（保存核对条码等）。"""
        info = self._details(ident)
        # Deezer / iTunes 不给介质，界面会提示确认实物介质。
        formats = [f for f in [str(m.get('format') or '') for m in info.get('media') or []] + [info.get('format') or ''] if f]
        if medium and formats and not medium_accepts(medium, formats):
            raise ValidationError({'cd': '这一发行版本没有 CD 介质，请选择正确版本',
                                   'vinyl': '这一发行版本没有黑胶介质，请选择正确版本'}.get(medium, '发行版本介质不符'))
        return info

    def _details(self, ident):
        if isinstance(ident,str) and ident.startswith('discogs-'):
            if not self.discogs: raise ValidationError('备用发行资料来源未启用')
            return self.discogs.release_details(ident)
        if isinstance(ident,str) and ident.startswith('deezer-'):
            if not self.deezer: raise ValidationError('Deezer 发行资料来源未启用')
            return self.deezer.release_details(ident)
        if isinstance(ident,str) and ident.startswith('itunes-'):
            if not self.itunes: raise ValidationError('iTunes 发行资料来源未启用')
            return self.itunes.release_details(ident)
        if isinstance(ident,str) and ident.startswith('ndl-'):
            if not self.ndl: raise ValidationError('国会图书馆（NDL）发行资料来源未启用')
            return self.ndl.release_details(ident)
        if not isinstance(ident,str) or not re.fullmatch(r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}',ident):
            raise ValidationError('发行版本编号不正确')
        with self.catalog_lock:
            if ident in self.release_cache: return self.release_cache[ident]
            r=self._mb_json('https://musicbrainz.org/ws/2/release/'+ident+'?'+urlencode({'fmt':'json','inc':'artist-credits+labels+recordings'}))
            media=r.get('media',[])
            labels=r.get('label-info',[])
            tracks, discs = [], []
            for i, disc in enumerate(media):
                disc_position = disc.get('position') if type(disc.get('position')) is int else i + 1
                disc_tracks = []
                for j, track in enumerate(disc.get('tracks') or []):
                    name = track.get('title') or (track.get('recording') or {}).get('title', '')
                    if not isinstance(name, str) or not name.strip(): continue
                    track_position = track.get('position') if type(track.get('position')) is int else j + 1
                    # Some MB CD releases have 'number' but omit 'position'.
                    if 'position' not in track and str(track.get('number', '')).isdigit():
                        track_position = int(track['number'])
                    row = {'position': track_position, 'title': name[:500]}
                    label = str(track.get('number') or '').strip()
                    if label and not label.isdigit() and len(label) <= 8: row['number'] = label   # 黑胶的 A1 / B2
                    length = track.get('length')
                    if type(length) is not int: length = (track.get('recording') or {}).get('length')
                    if type(length) is int and 0 <= length <= 86400000: row['lengthMs'] = length
                    disc_tracks.append(row)
                    if len(tracks) < 500: tracks.append(f"{disc_position}-{track_position} {name}"[:500])
                discs.append({'position': disc_position, 'format': disc.get('format') or '',
                              'title': disc.get('title') or '', 'tracks': disc_tracks})
            info=clean_release_info({'catalogNumber':' / '.join(l.get('catalog-number','') for l in labels if l.get('catalog-number')),
                'barcode':r.get('barcode',''),'label':' / '.join(l.get('label',{}).get('name','') for l in labels if l.get('label')),
                'country':r.get('country',''),'releaseDate':r.get('date',''),'edition':r.get('disambiguation',''),
                'packaging':r.get('packaging') or '', 'format':' + '.join(str(m.get('format','')) for m in media),'discCount':str(len(media)), 'tracklist':tracks[:500], 'media':discs})
            if len(self.release_cache)>=200: self.release_cache.clear()
            self.release_cache[ident]=info
            return info

    def close(self):
        pass
