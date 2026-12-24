"""副本和作品关联、封面缓存与来源核验。"""
import json
from domain import ValidationError
from covers import artwork_url
from musicbrainz import SourceUnavailable, SourceNotFound, BadSource, is_uuid
from .rules import ARTWORK_MISS_TTL, SourceUnavailableError, _image_ext


class WorkArtwork:
    # ── 副本-作品关联 ──
    def check_work(self, artist, rg_mbid):
        """核对作品属于已确认的艺人，返回艺人编号；不写入。"""
        name = self._check_artist(artist)
        binding = self._binding(name)
        if not binding: raise ValidationError('请先确认这位艺人的身份')
        if not is_uuid(rg_mbid): raise ValidationError('作品编号不正确')
        if not self._rg_credits_artist(rg_mbid, binding['artistMbid']):
            raise ValidationError('这个作品不属于已确认的艺人，请重新核对')
        return binding['artistMbid']

    def work_link(self, artist, record_id, rg_mbid, expected_rg, record_artist, record_title):
        artist_mbid = self.check_work(artist, rg_mbid)
        with self.write_lock:
            return self.store.link_record_work(record_id, artist_mbid, rg_mbid,
                                               expected_rg, record_artist, record_title)

    def work_unlink(self, record_id, expected_rg):
        with self.write_lock:
            return self.store.unlink_record_work(record_id, expected_rg)

    def _rg_credits_artist(self, rg_mbid, artist_mbid):
        """先查本地目录缓存；未命中或不含该艺人时，向来源核对 artist-credit。"""
        with self._known_lock:
            self._known = None  # 页缓存可能在集合构建后写入：核对前重建
        if self._rg_known(rg_mbid):
            for sub in ('catalog', 'release-groups'):
                for path in (self.cache_dir / sub).glob('*.json'):
                    data = self._read_json_file(path)
                    for w in (data or {}).get('works', []):
                        if isinstance(w, dict) and w.get('mbid') == rg_mbid:
                            return artist_mbid in (w.get('artistMbids') or [])
        try:
            data = self._single('rgdetail:' + rg_mbid,
                                lambda: self.mb.get('release-group/' + rg_mbid,
                                                    {'inc': 'artist-credits', 'fmt': 'json'}))
        except SourceNotFound:
            raise ValidationError('资料库中不存在这个作品编号') from None
        except (SourceUnavailable, BadSource) as exc:
            raise SourceUnavailableError(str(exc)) from None
        credit = [c for c in data.get('artist-credit', []) if isinstance(c, dict)]
        return any(isinstance(c.get('artist'), dict) and c['artist'].get('id') == artist_mbid for c in credit)

    def _rg_known(self, mbid):
        with self._known_lock:
            if self._known is None:
                known = set()
                for sub in ('catalog', 'release-groups'):
                    for path in (self.cache_dir / sub).glob('*.json'):
                        data = self._read_json_file(path)
                        for w in (data or {}).get('works', []):
                            if isinstance(w, dict) and isinstance(w.get('mbid'), str):
                                known.add(w['mbid'])
                self._known = known
            return mbid in self._known

    # ── 目录封面（CAA 组级代表图；不是用户持有的 CD 版封面）──
    def artwork(self, rg_mbid):
        if not is_uuid(rg_mbid): raise ValidationError('作品编号不正确')
        if not self._rg_known(rg_mbid): raise ValidationError('作品不在本地目录缓存中')
        art_dir = self.cache_dir / 'artwork'
        for ext, mime in (('jpg', 'image/jpeg'), ('png', 'image/png'), ('webp', 'image/webp')):
            path = art_dir / f'{rg_mbid}.{ext}'
            if path.is_file(): return {'data': path.read_bytes(), 'mime': mime}
        miss_path = art_dir / (rg_mbid + '.miss.json')
        miss = self._read_json_file(miss_path)
        if miss and self._fresh(miss, ARTWORK_MISS_TTL):
            return None  # 来源确认无图（1 天负缓存）
        key = 'art:' + rg_mbid
        if self._suppressed(key):
            raise SourceUnavailableError('封面服务暂时不可用，请稍后重试')
        try:
            with self._caa_lock:
                wait = 1.1 - (self._clock() - self._caa_last)
                if wait > 0: self._sleep(wait)
                self._caa_last = self._clock()
            listing = json.loads(self.covers.read(f'https://coverartarchive.org/release-group/{rg_mbid}',
                                                  1024 * 1024) or b'{}')
            images = listing.get('images', []) if isinstance(listing, dict) else []
            front = next((i for i in images if isinstance(i, dict) and i.get('front') and i.get('approved')), None)
            if not front:
                self._write_json_file(miss_path, {'ts': self._wall()})
                return None
            url = (front.get('thumbnails') or {}).get('500') \
                or (front.get('thumbnails') or {}).get('large') or front.get('image', '')
            if url.startswith('http://'): url = 'https://' + url[7:]
            data = self.covers.read(artwork_url(url), 2 * 1024 * 1024)
            ext, mime = _image_ext(data)
            art_dir.mkdir(parents=True, exist_ok=True)
            (art_dir / f'{rg_mbid}.{ext}').write_bytes(data)
            miss_path.unlink(missing_ok=True)
            return {'data': data, 'mime': mime}
        except ValidationError:
            self._mark_suppress(key)
            raise SourceUnavailableError('封面暂时读取失败，请稍后重试') from None
