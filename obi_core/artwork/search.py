"""iTunes 和 MusicBrainz 并行检索与结果合并。"""
import threading
from domain import ValidationError
from .matching import album_key, normalized


class LayeredSearch:
    def itunes_leg(self,title,artist,stop=None,acc=None):
        """iTunes：艺人目录（日本→美国）→ 关键词直搜；任一步出现精确匹配即停，stop 置位也停。
        结果边查边写入 acc，调用方不必等整条腿跑完就能读到已有候选。"""
        acc=acc if acc is not None else {'candidates':[],'warnings':[],'checked':[]}
        candidates,warnings,checked=acc['candidates'],acc['warnings'],acc['checked']
        halted=lambda:bool(stop and stop.is_set())
        for country in ('JP','US'):
            if halted():return acc
            checked.append('iTunes '+country)
            try:
                for a in self.artist_catalog(artist,country):
                    if not a.get('artworkUrl100'):continue
                    c=self.candidate(title,artist,a.get('collectionName',''),a.get('artistName',''),f"{country}-{a['collectionId']}",a['artworkUrl100'],a.get('releaseDate','')[:4],page=a.get('collectionViewUrl',''),country=country)
                    if c['score']>=.65:candidates.append(c)
            except ValidationError as exc:warnings.append(f'iTunes {country}：{exc}')
            if any(c['exact'] for c in candidates):return acc
        for country in ('JP','US'):
            if halted():return acc
            checked.append(f'iTunes 关键词（{country}）')
            try:candidates.extend(self.term_candidates(title,artist,country))
            except ValidationError as exc:warnings.append(f'iTunes 关键词（{country}）：{exc}')
            if any(c['exact'] for c in candidates):break
        return acc

    def archive_leg(self,title,artist):
        candidates=[];warnings=[]
        try:candidates.extend(self.archive_candidates(title,artist))
        except ValidationError as exc:warnings.append(str(exc))
        return candidates,warnings,['MusicBrainz / Cover Art Archive']

    def layered_search(self,title,artist,hedge=2.0):
        """iTunes 与 MusicBrainz / CAA 是不同主机、各自限速，因此并行查：iTunes 迟迟没有精确匹配（>hedge 秒）
        或已跑完仍无精确匹配时启动 MusicBrainz 一腿；iTunes 很快精确命中则不打扰 MusicBrainz。
        任何一腿先拿到精确匹配就收工，另一腿被叫停（iTunes 逐步限速最慢，常是它在拖）。
        合并、排序、去重与串行版一致。"""
        from concurrent.futures import ThreadPoolExecutor, wait, FIRST_COMPLETED
        exact=lambda cs:any(c['exact'] for c in cs)
        with self.catalog_lock:
            stop=threading.Event();acc={'candidates':[],'warnings':[],'checked':[]}
            pool=ThreadPoolExecutor(max_workers=2)
            try:
                itunes=pool.submit(self.itunes_leg,title,artist,stop,acc)
                archive=None
                done,_=wait([itunes],timeout=hedge)
                if not done or not exact(acc['candidates']):
                    archive=pool.submit(self.archive_leg,title,artist)
                pending={f for f in (itunes,archive) if f is not None}   # 已完成的也放进去，wait 会立刻返回
                more=([],[],[])
                while pending:
                    done,pending=wait(pending,return_when=FIRST_COMPLETED)
                    if archive in done:
                        more=archive.result()
                        if exact(more[0]):stop.set();break   # MusicBrainz 先命中：iTunes 剩余步骤不必再跑
                    if itunes in done and exact(acc['candidates']):break
                if archive and archive.done() and more==([],[],[]):more=archive.result()
            finally:
                stop.set();pool.shutdown(wait=False)   # 多余的一腿不再等待，只会在后台补缓存
            candidates=list(acc['candidates'])+list(more[0]);warnings=list(acc['warnings'])+list(more[1])
            checked=list(acc['checked'])+list(more[2])
            candidates.sort(key=lambda c:(c['exact'],c['score']),reverse=True)
            # Repeated catalog entries with the same title and image need one choice.
            unique={}
            for c in candidates:
                key=(normalized(c['artist']),album_key(c['title']),c['thumbnail'])
                unique.setdefault(key,c)
            return {'candidates':list(unique.values())[:6],'source':'自动多源','country':'AUTO','checked':checked,'warnings':warnings}
