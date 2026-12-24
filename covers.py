"""封面服务入口、发行身份与下载。请求和候选共用当前实例的锁及缓存。"""
from contextlib import closing
import sqlite3
from pathlib import Path
import base64
import json
import re
import threading
import time
from urllib.parse import urlencode, urlsplit
from urllib.request import build_opener
from domain import ValidationError
from obi_core.artwork.matching import normalized, album_key, similarity, artist_variants, artist_matches
from obi_core.artwork.transport import CoverTransport, SafeRedirect, artwork_url
from obi_core.artwork.sources import CoverSources
from obi_core.artwork.search import LayeredSearch


# 旧工具与目录服务直接从 covers 导入这些函数。
__all__ = ['CoverService', 'SafeRedirect', 'artwork_url', 'normalized', 'album_key',
           'similarity', 'artist_variants', 'artist_matches']


class CoverService(CoverTransport, CoverSources, LayeredSearch):
    def __init__(self, cache_path=None, mb=None):
        self.cache_path = cache_path
        self.mb = mb  # MusicBrainzClient：MusicBrainz HTTP 路径接入全应用共用节流
        self.catalog_lock = threading.Lock()
        self.cache_lock = threading.Lock()   # 只保护响应缓存的读写，不含网络等待
        self.host_locks = {}                 # 按来源主机限速：不同主机的请求可以并行
        self.host_locks_guard = threading.Lock()
        self.responses = {}
        self.last_request = {}
        if cache_path:
            Path(cache_path).parent.mkdir(parents=True, exist_ok=True)
            with closing(sqlite3.connect(cache_path)) as db, db:
                db.execute("CREATE TABLE IF NOT EXISTS responses(url TEXT PRIMARY KEY, at REAL, data TEXT)")
        self.cache = {}
        self.choices = {}
        self.images = {}
        self.fallbacks = {}   # (标题, 艺人, 版本) → 退路封面候选或 None
        # RLock：search 持锁期间会调用 candidate，candidate 内也要登记 choices
        self.lock = threading.RLock()
        self.last_search = 0
        self.opener = build_opener(SafeRedirect())

    def release_identity(self, release_id):
        """已确认 MusicBrainz 发行版的规范标题 / 艺人 / release-group（日版常署名与翻译名，iTunes 与目录用的是原名）。"""
        if not re.fullmatch(r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}', str(release_id or '')): return None
        try:
            r=self.metadata('https://musicbrainz.org/ws/2/release/'+release_id+'?'+urlencode({'inc':'artist-credits+release-groups','fmt':'json'}))
        except ValidationError:
            return None
        g=r.get('release-group') or {}
        artist=''.join((c.get('artist') or {}).get('name','')+c.get('joinphrase','') for c in r.get('artist-credit',[]) if isinstance(c,dict))
        gid=g.get('id','') if re.fullmatch(r'[0-9a-f-]{36}',str(g.get('id',''))) else ''
        return {'title':g.get('title') or r.get('title',''),'artist':artist,'group':gid,'groupTitle':g.get('title','')}

    def search(self, title, artist, country='AUTO', release_id=None):
        title, artist = str(title).strip(), str(artist).strip()
        if not title or not artist: raise ValidationError('请先填写专辑名和艺人')
        if max(len(title),len(artist)) > 500: raise ValidationError('专辑名或艺人过长')
        if country == 'AUTO':
            result=self.layered_search(title, artist)
            ident=self.release_identity(release_id) if release_id else None
            if not ident or (normalized(ident['title'])==normalized(title) and normalized(ident['artist'])==normalized(artist)): return result
            return self.merge_identity(result, ident)
        if country not in ('JP','US'): raise ValidationError('请选择日本或美国资料库')
        key=(title, artist, country)
        with self.lock:
            hit=self.cache.get(key)
            if hit and time.monotonic()-hit[0]<3600: return hit[1]
            if time.monotonic()-self.last_search<3.1: raise ValidationError('查询较频繁，请稍等几秒后重试')
            self.last_search=time.monotonic()
            raw=self.read('https://itunes.apple.com/search?'+urlencode({'term':title+' '+artist,'country':country,'media':'music','entity':'album','limit':8}), 1024*1024)
            try: results=json.loads(raw).get('results',[])
            except (ValueError,AttributeError): raise ValidationError('封面服务返回的数据无法读取，请重试')
            candidates=[]
            for item in results:
                url=item.get('artworkUrl100','')
                if not url: continue
                try: artwork_url(url)
                except ValidationError: continue
                candidates.append(self.candidate(title,artist,item.get('collectionName',''),item.get('artistName',''),
                    f"{country}-{item.get('collectionId')}",url,str(item.get('releaseDate',''))[:4],country=country))
            candidates.sort(key=lambda x:x['score'],reverse=True)
            result={'candidates':candidates[:6],'source':'iTunes','country':country}
            self.cache[key]=(time.monotonic(),result)
            return result

    def merge_identity(self, result, ident):
        """用发行版的规范名再查一遍，并补上同一 release-group 的封面（版次可能不同，仅作展示、由用户点选）。"""
        more=[]
        if ident['title'] and ident['artist']:
            more=self.layered_search(ident['title'], ident['artist'])['candidates']
        if ident['group']:
            try:
                u=self.group_front(ident['group'])
                if u:
                    c=self.candidate(ident['title'],ident['artist'],ident['groupTitle'],ident['artist'],'CAA-'+ident['group'],u,
                                     provider='MusicBrainz / Cover Art Archive',page='https://musicbrainz.org/release-group/'+ident['group'])
                    c['exact']=False   # 同专辑不同版次的图，只作候选
                    more.append(c)
            except ValidationError:pass
        merged={}
        for c in list(result['candidates'])+more:
            merged.setdefault((normalized(c['artist']),album_key(c['title']),c['thumbnail']),c)
        out=sorted(merged.values(),key=lambda c:(c['exact'],c['score']),reverse=True)
        return {**result,'candidates':out[:8],'checked':result.get('checked',[])+['发行版规范名']}

    def download(self, token):
        with self.lock:
            if token in self.images: return self.images[token]
            item=self.choices.get(token)
        m=re.fullmatch(r'CAAR-([0-9a-f-]{36})',str(token))
        if not item and m:   # 此发行版的正面图：无需先搜索，由前端直接给出候选
            item={'url':f'https://coverartarchive.org/release/{m.group(1)}/front-1200','provider':'Cover Art Archive（此版本）',
                  'page':'https://musicbrainz.org/release/'+m.group(1),'title':'此版本的封面','artist':'','country':'AUTO'}
        if not item and isinstance(token, str) and token.startswith('https://'):
            # 用户直接给的封面地址（Bandcamp 专辑页右键复制的图片地址、Deezer 等）：
            # 只认受支持主机，仍走同一套落盘与备份。
            safe = artwork_url(token)
            host = urlsplit(safe).hostname or ''
            if 'dzcdn' in host: provider = 'Deezer（此版本）'
            elif 'bcbits' in host: provider = 'Bandcamp（此版本）'
            elif 'mzstatic' in host: provider = 'iTunes（此版本）'
            else: provider = 'Cover Art Archive（此版本）'
            item={'url':safe,'provider':provider,'page':'','title':'此版本的封面','artist':'','country':'AUTO'}
        if not item: raise ValidationError('候选封面已过期，请重新查找')
        data=self.read(artwork_url(item['url']),2*1024*1024)
        if data.startswith(b'\xff\xd8\xff'): mime='image/jpeg'
        elif data.startswith(b'\x89PNG\r\n\x1a\n'): mime='image/png'
        elif data.startswith(b'RIFF') and data[8:12]==b'WEBP': mime='image/webp'
        else: raise ValidationError('返回的文件不是受支持的封面图片')
        result={'cover':f'data:{mime};base64,'+base64.b64encode(data).decode(),
            'coverSource':{'provider':item.get('provider','iTunes'),'page':item.get('page',''),'title':item['title'],'artist':item['artist'],'url':item['url'],'country':item['country']}}
        with self.lock:self.images[token]=result
        return result
