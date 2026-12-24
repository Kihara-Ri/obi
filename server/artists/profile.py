"""人工绑定、资料面板和本地收藏关联。"""
from domain import ValidationError
from musicbrainz import SourceUnavailable, SourceNotFound, BadSource, is_uuid, lucene_quote
from storage import uid, now
from .rules import HOLDING_STATUSES, PROFILE_TTL, SEARCH_LIMIT, SourceUnavailableError, normalize_artist, strict_key


class ArtistProfile:
    # ── 人工绑定 ──
    def candidates(self, query):
        """只按名称查候选，不绑定；供先看后定的调用方使用（resolve 遇到唯一候选会直接绑定）。"""
        name = self._check_artist(query)
        try:
            found = self._single('search:' + strict_key(name), lambda: self.mb.get('artist', {
                'query': 'artist:' + lucene_quote(name), 'fmt': 'json', 'limit': SEARCH_LIMIT}))
        except (SourceUnavailable, BadSource) as exc:
            raise SourceUnavailableError(str(exc)) from None
        return [{'mbid': a['id'], 'name': str(a.get('name', '')), 'type': a.get('type') or None,
                 'area': (a.get('area') or {}).get('name') or a.get('country') or None,
                 'disambiguation': a.get('disambiguation') or None}
                for a in found.get('artists', []) if isinstance(a, dict) and is_uuid(a.get('id'))]

    def identify(self, artist, artist_mbid):
        """联网核对编号，返回 (艺人名, 资料库名称)；不写入。"""
        name = self._check_artist(artist)
        if not is_uuid(artist_mbid): raise ValidationError('艺人编号不正确')
        try:
            detail = self._single('artist:' + artist_mbid,
                                  lambda: self.mb.get('artist/' + artist_mbid,
                                                      {'inc': 'aliases+genres', 'fmt': 'json'}))
        except SourceNotFound:
            raise ValidationError('资料库中不存在这个艺人编号') from None
        except (SourceUnavailable, BadSource) as exc:
            raise SourceUnavailableError(str(exc)) from None
        return name, str(detail.get('name') or artist_mbid)

    def bind(self, artist, artist_mbid, expected_artist_mbid):
        name, source_name = self.identify(artist, artist_mbid)
        with self.write_lock:
            return self.store.bind_artist_identity(name, artist_mbid, source_name,
                                                   'manual', expected_artist_mbid)

    # ── 资料面板 ──
    def profile(self, artist, refresh=False):
        name = self._check_artist(artist)
        binding = self._binding(name)
        if not binding:
            return {'artist': name, 'status': 'needs_resolution', 'profile': None, 'identityError': None,
                    'identities': None, 'collection': self._collection(name), 'workLinks': {},
                    'sourceState': self._state()}
        mbid = binding['artistMbid']
        path = self.cache_dir / 'artist' / (mbid + '.json')
        cached = self._read_json_file(path)
        if cached and not refresh:
            fresh = self._fresh(cached, PROFILE_TTL)
            state = self._state(cached.get('fetchedAt'), 'fresh' if fresh else 'stale', not fresh)
            return self._profile_response(name, binding, cached.get('data'), state)
        try:
            raw = self._single('artist:' + mbid,
                               lambda: self.mb.get('artist/' + mbid, {'inc': 'aliases+genres', 'fmt': 'json'}))
        except SourceNotFound:
            # 绑定的 MBID 已失效：保留原绑定，标为需重新确认；旧缓存仍可显示
            state = self._state(cached.get('fetchedAt') if cached else None,
                                'stale' if cached else 'missing', False, '资料身份需重新确认')
            resp = self._profile_response(name, binding, cached.get('data') if cached else None, state)
            resp['identityError'] = 'invalid'
            return resp
        except (SourceUnavailable, BadSource) as exc:
            if cached:  # 网络失败但有缓存：保留内容，标记来源失败
                state = self._state(cached.get('fetchedAt'), 'stale', True, str(exc))
                return self._profile_response(name, binding, cached.get('data'), state)
            raise SourceUnavailableError(str(exc)) from None
        data = normalize_artist(raw)
        fetched_at = now()
        self._write_json_file(path, {'fetchedAt': fetched_at, 'ts': self._wall(), 'data': data})
        return self._profile_response(name, binding, data, self._state(fetched_at, 'fresh'))

    def _profile_response(self, name, binding, data, state):
        return {'artist': name, 'status': 'bound', 'profile': data, 'identityError': None,
                'identities': binding, 'collection': self._collection(name),
                'workLinks': self._work_links_view(name, binding), 'sourceState': state,
                **self._release_checks(name)}

    def _release_checks(self, name):
        live = self._live_records(name)
        return {'pendingReleaseChecks': len(self.releases.pending(live)), 'copyChecks': self.releases.states(live)}

    def _live_records(self, name):
        return [r for r in self._records_of(name) if r.get('status') != 'trash']

    def _collection(self, name):
        recs = self._records_of(name)
        counts = {'holding': 0, 'shipping': 0, 'sold': 0}
        payload = []
        for r in recs:
            if r['status'] == 'trash': continue
            if r['status'] in HOLDING_STATUSES: counts['holding'] += 1
            elif r['status'] == 'shipping': counts['shipping'] += 1
            elif r['status'] == 'sold': counts['sold'] += 1
            payload.append({k: r.get(k, '') for k in ('id', 'title', 'status', 'cover',
                                                      'version', 'pressing', 'obi')})
        return {'counts': counts, 'records': payload}

    def _work_links_view(self, name, binding):
        """关联展示视图。confirmed = 手动确认且快照仍对得上；release = 副本发行版或条码精确对应的作品
        （现算、不写账本，手动确认优先）；stale = 记录改名/换绑后的旧关联，待重新确认。
        不存在的记录忽略，不复活。"""
        links = self.store.record_work_links()
        recs = {r['id']: r for r in self._records_of(name)}
        out = {}
        mbid = binding['artistMbid']
        for rid, link in links.items():
            if not isinstance(link, dict): continue
            r = recs.get(rid)
            if r is None: continue
            confirmed = (link.get('artistMbid') == mbid
                         and link.get('recordArtist') == r.get('artist')
                         and link.get('recordTitle') == r.get('title'))
            out[rid] = {'releaseGroupMbid': link.get('releaseGroupMbid'), 'artistMbid': link.get('artistMbid'),
                        'state': 'confirmed' if confirmed else 'stale'}
        exact = self.releases.groups([r for r in recs.values() if r.get('status') != 'trash'])
        for rid, rg in exact.items():
            if out.get(rid, {}).get('state') == 'confirmed': continue
            out[rid] = {'releaseGroupMbid': rg, 'artistMbid': mbid, 'state': 'release'}
        return out

    def check_releases(self, artist):
        """按副本的发行版 ID（没有则条码）向来源核对所属作品（每次至多 CHECK_LIMIT 个），返回最新关联视图。"""
        name = self._check_artist(artist)
        binding = self._binding(name)
        if not binding: raise ValidationError('请先确认这位艺人的身份')
        remaining, error = self.releases.check(self._live_records(name))
        return {'workLinks': self._work_links_view(name, binding), **self._release_checks(name),
                'pendingReleaseChecks': remaining, 'error': error}
