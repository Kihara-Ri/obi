"""来源目录、候选打分、按介质筛选与备用封面。"""
import re
import time
from urllib.parse import urlencode, quote
from domain import ValidationError, medium_accepts
from kana import romaji
from .matching import album_key, artist_matches, similarity
from .transport import artwork_url


class CoverSources:
    def artist_catalog(self, artist, country):
        base='https://itunes.apple.com/'
        matches=self.metadata(base+'search?'+urlencode({'term':artist,'entity':'musicArtist','limit':5,'country':country,'lang':'ja_jp' if country=='JP' else 'en_us'})).get('results',[])
        # Never silently adopt the first homonymous/unrelated artist.
        matches=[a for a in matches if artist_matches(artist, a.get('artistName',''), loose=True)]
        albums=[]
        for a in matches[:2]:
            data=self.metadata(base+'lookup?'+urlencode({'id':a['artistId'],'entity':'album','limit':200,'country':country,'lang':'ja_jp' if country=='JP' else 'en_us'}))
            albums.extend(x for x in data.get('results',[]) if x.get('collectionId'))
        return albums

    def candidate(self, title, artist, name, who, token, url, year='', provider='iTunes', page='', country='AUTO'):
        artwork_url(url)
        tk, nk = album_key(title), album_key(name)
        t_sim = similarity(tk, nk)
        # 标题是官方发行名的前缀（或反之）＝刻意用短名指代全名发行，按强匹配计；
        # 如「歌物語2」对应「歌物語2 -〈物語〉シリーズ主題歌集-」。exact 仍要求全等。
        if len(tk) >= 2 and len(nk) >= 2 and (nk.startswith(tk) or tk.startswith(nk)):
            t_sim = max(t_sim, .95)
        # iTunes 常把日文标题罗马字化（キセキ → Kiseki）：艺人对得上时，假名与罗马字等价算同名。
        same_artist = artist_matches(artist, who)
        if same_artist and tk != nk:
            rk, rn = album_key(romaji(title)), album_key(romaji(name))
            if rk == rn: tk, nk, t_sim = rk, rn, 1.0
        exact = tk == nk and same_artist
        c={'token':token,'title':name,'artist':who,'thumbnail':url,'year':year,'provider':provider,
           'score':round(.65*t_sim+.35*similarity(artist,who),3),'exact':exact}
        with self.lock: self.choices[token]={**c,'url':re.sub(r'/100x100bb\.', '/1200x1200bb.',url),'country':country,'page':page}
        return c

    def group_medium_front(self, gid, medium='cd'):
        """Prefer the front art of a release in the chosen medium (D-053): the group slot is often another medium's cover
        (vinyl art for a CD, or the CD art for a vinyl)."""
        try:
            releases=self.metadata('https://musicbrainz.org/ws/2/release?'+urlencode({'release-group':gid,'fmt':'json','limit':25,'inc':'media'})).get('releases',[])
        except ValidationError:
            return None
        same=[r['id'] for r in releases if medium_accepts(medium,[m.get('format') or '' for m in r.get('media',[])])]
        for rid in same[:2]:
            try:
                art=self.metadata('https://coverartarchive.org/release/'+rid)
                front=next((i for i in art.get('images',[]) if i.get('front') and i.get('approved')),None)
                if front:
                    u=front.get('thumbnails',{}).get('500') or front.get('thumbnails',{}).get('large') or front.get('image','')
                    if u.startswith('http://'):u='https://'+u[7:]
                    return u
            except ValidationError:
                continue
        return None

    def group_front(self, gid, medium='cd'):
        """同一张专辑（release-group）的正面图：先找其中所选介质版本的，再退到专辑组自己的图；没有返回 None。"""
        url=self.group_medium_front(gid, medium)
        if url:return url
        art=self.metadata('https://coverartarchive.org/release-group/'+gid)
        front=next((i for i in art.get('images',[]) if i.get('front') and i.get('approved')),None)
        if not front:return None
        url=front.get('thumbnails',{}).get('500') or front.get('thumbnails',{}).get('large') or front.get('image','')
        return 'https://'+url[7:] if url.startswith('http://') else url

    def fallback(self, title, artist, release_id=None, medium='cd'):
        """版本自己没有正面图时的退路（版本卡片与选用后的自动匹配共用）：
        同一张专辑的封面（已确认 MusicBrainz 版本的 release-group；否则同名同艺人的专辑组）→ 同名同艺人的 iTunes 数字封面。
        只取名字精确对上的，宁可没有也不拿别的专辑；kind 说明借的是哪一种，界面据此提示「不一定是这个版本的包装」。"""
        title, artist = str(title).strip(), str(artist).strip()
        key=(title, artist, str(release_id or ''), medium)
        with self.lock:
            if key in self.fallbacks: return self.fallbacks[key]
        found=None
        ident=self.release_identity(release_id) if release_id else None
        if ident and ident['group']:
            try:
                url=self.group_front(ident['group'], medium)
                if url:
                    found={**self.candidate(ident['title'] or title, ident['artist'] or artist, ident['groupTitle'] or title,
                                            ident['artist'] or artist, 'CAA-'+ident['group'], url,
                                            provider='MusicBrainz / Cover Art Archive',
                                            page='https://musicbrainz.org/release-group/'+ident['group']), 'kind':'album'}
            except ValidationError: pass
        if not found and title and artist:
            choices=self.search(title, artist, 'AUTO', release_id)['candidates']
            album=next((c for c in choices if c['exact'] and 'Cover Art Archive' in c.get('provider','')), None)
            digital=next((c for c in choices if c['exact'] and c.get('provider')=='iTunes'), None)
            found={**album,'kind':'album'} if album else {**digital,'kind':'digital'} if digital else None
        with self.lock: self.fallbacks[key]=found
        return found

    def archive_candidates(self,title,artist):
        # Quoted Lucene values keep punctuation in album/artist names literal.
        lucene_quote=lambda v:'"'+v.replace('\\','\\\\').replace('"','\\"')+'"'
        url='https://musicbrainz.org/ws/2/release-group/?'+urlencode({'query':f'releasegroup:{lucene_quote(title)} AND artist:{lucene_quote(artist)}','fmt':'json','limit':5}, quote_via=quote)
        groups=self.metadata(url).get('release-groups',[])
        # Artist spellings vary wildly (CV roles, ！/!, ø); retry title-only and gate by score.
        if not groups:
            time.sleep(1.2)
            url='https://musicbrainz.org/ws/2/release-group/?'+urlencode({'query':f'releasegroup:{lucene_quote(title)}','fmt':'json','limit':10}, quote_via=quote)
            groups=self.metadata(url).get('release-groups',[])
        wanted=[]
        for g in groups[:4]:
            name=g.get('title','');who=''.join(c.get('name',c.get('artist',{}).get('name',''))+c.get('joinphrase','') for c in g.get('artist-credit',[]))
            if similarity(title,name)<.65 or not artist_matches(artist,who,loose=True):continue
            if not re.fullmatch(r'[0-9a-f-]{36}',g.get('id','')):continue
            wanted.append((g,name,who))
        # 各专辑组互不依赖：并行取图（MusicBrainz 仍由共用节流排队，CAA 是另一主机，可同时进行）
        from concurrent.futures import ThreadPoolExecutor
        with ThreadPoolExecutor(max_workers=max(1,len(wanted))) as pool:
            futures=[pool.submit(self.group_front,g['id']) for g,_,_ in wanted]
        candidates=[]
        for (g,name,who),future in zip(wanted,futures):
            gid=g['id']
            try:url=future.result()
            except ValidationError:continue
            if not url:continue
            try:c=self.candidate(title,artist,name,who,'CAA-'+gid,url,g.get('first-release-date','')[:4],'MusicBrainz / Cover Art Archive','https://musicbrainz.org/release-group/'+gid)
            except ValidationError:continue
            # A group can represent different editions; multiple matches remain manual.
            if 'Live' in g.get('secondary-types',[]) and 'live' not in title.casefold():c['exact']=False
            candidates.append(c)
        return candidates

    def term_candidates(self, title, artist, country):
        """艺人目录查不中时的兜底腿：按「标题+艺人」关键词直搜 iTunes 目录（如合辑、
        艺人署名与目录不一致的发行）。候选走同一打分与 0.65 门槛。"""
        base='https://itunes.apple.com/'
        results=self.metadata(base+'search?'+urlencode({'term':title+' '+artist,'entity':'album','limit':8,'country':country,'lang':'ja_jp' if country=='JP' else 'en_us'})).get('results',[])
        out=[]
        for a in results:
            if not a.get('artworkUrl100'):continue
            c=self.candidate(title,artist,a.get('collectionName',''),a.get('artistName',''),f"{country}-{a['collectionId']}",a['artworkUrl100'],a.get('releaseDate','')[:4],page=a.get('collectionViewUrl',''),country=country)
            if c['score']>=.65:out.append(c)
        return out
