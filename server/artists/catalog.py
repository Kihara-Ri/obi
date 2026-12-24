"""作品目录分页与刷新轮次。"""
from domain import ValidationError, ConflictError
from musicbrainz import SourceUnavailable, BadSource, is_uuid
from storage import uid, now
from .rules import PAGE_LIMIT, PROFILE_TTL, ROUND_TTL, SourceUnavailableError, normalize_work, work_sort_key


class WorkCatalog:
    # ── 作品目录 ──
    def catalog(self, artist, offset, refresh=False, round_id=None):
        name = self._check_artist(artist)
        try:
            offset = int(offset)
        except (TypeError, ValueError):
            raise ValidationError('分页参数不正确') from None
        if offset < 0: raise ValidationError('分页参数不正确')
        binding = self._binding(name)
        if not binding:
            return {'artist': name, 'status': 'needs_resolution'}
        mbid = binding['artistMbid']
        snap_path = self.cache_dir / 'catalog' / (mbid + '.json')
        snap = self._read_json_file(snap_path)
        if snap and not refresh:
            # 默认先返回已有缓存；过期快照带 refreshSuggested，由前端在抽屉内后台刷新
            fresh = self._fresh(snap, PROFILE_TTL)
            state = self._state(snap.get('fetchedAt'), 'fresh' if fresh else 'stale', not fresh)
            works = [w for w in snap.get('works', []) if isinstance(w, dict)]
            if offset == 0:
                return self._page(mbid, None, 0, works, len(works), len(works), None, True, None, state)
            chunk = works[offset:offset + PAGE_LIMIT]
            nxt = offset + len(chunk)
            return self._page(mbid, None, offset, chunk, len(chunk), len(works),
                              nxt if nxt < len(works) else None, True, None, state)
        rnd = self._read_json_file(self.cache_dir / 'rounds' / (mbid + '.json'))
        if round_id is not None:
            if (not isinstance(rnd, dict) or rnd.get('id') != round_id
                    or not self._fresh(rnd, ROUND_TTL)):
                raise ConflictError('刷新轮次已过期，请重新开始')
        elif isinstance(rnd, dict) and self._fresh(rnd, ROUND_TTL):
            pass  # 仍有进行中的轮次：refresh=1 不另起炉灶，继续同一轮
        else:
            rnd = {'id': uid(), 'ts': self._wall(), 'count': None, 'seen': [], 'pages': {}}
        state = self._state(snap.get('fetchedAt') if snap else None, 'stale' if snap else 'missing')
        try:
            page = self._catalog_page(mbid, offset, rnd, bool(refresh), state)
        except (SourceUnavailable, BadSource) as exc:
            if snap:
                # 刷新失败：保留旧完整快照供继续展示，明确标记来源失败与轮次错误
                return self._page(mbid, rnd.get('id'), offset, [], 0, len(snap.get('works', [])),
                                  None, False, str(exc),
                                  self._state(snap.get('fetchedAt'), 'stale', False, str(exc)))
            raise SourceUnavailableError(str(exc)) from None
        if page['complete']:
            works = sorted(page.pop('_all'), key=work_sort_key)
            fetched_at = now()
            self._write_json_file(snap_path, {'fetchedAt': fetched_at, 'ts': self._wall(), 'works': works})
            with self._known_lock: self._known = None
            (self.cache_dir / 'rounds' / (mbid + '.json')).unlink(missing_ok=True)
            return self._page(mbid, None, offset, works, len(works), len(works), None, True, None,
                              self._state(fetched_at, 'fresh'))
        self._write_json_file(self.cache_dir / 'rounds' / (mbid + '.json'), rnd)
        return page

    def _catalog_page(self, mbid, offset, rnd, refresh, state):
        page_path = self.cache_dir / 'release-groups' / f'{mbid}.{offset}.json'
        cached_page = None if refresh else self._read_json_file(page_path)
        if cached_page and isinstance(cached_page.get('count'), int):
            return self._finish_page(mbid, rnd, offset, cached_page['works'], cached_page['count'], state)
        data = self._single(f'rg:{mbid}:{offset}:{bool(refresh)}',
                            lambda: self.mb.get('release-group',
                                                {'artist': mbid, 'inc': 'artist-credits',
                                                 'release-group-status': 'website-default',
                                                 'limit': PAGE_LIMIT, 'offset': offset, 'fmt': 'json'}))
        if not isinstance(data, dict):
            raise BadSource('资料库返回了无法读取的目录')
        count = data.get('release-group-count', data.get('count'))
        groups = data.get('release-groups', [])
        if not isinstance(count, int) or not isinstance(groups, list):
            raise BadSource('资料库返回了无法读取的目录')
        works = [w for w in (normalize_work(g) for g in groups if isinstance(g, dict)) if w]
        # 空页可能是瞬时异常：不写入长期缓存，重试时重新请求来源
        if works or offset >= count:
            self._write_json_file(page_path, {'fetchedAt': now(), 'ts': self._wall(),
                                              'count': count, 'works': works})
        return self._finish_page(mbid, rnd, offset, works, count, state)

    def _finish_page(self, mbid, rnd, offset, works, count, state):
        works = [w for w in works if isinstance(w, dict)]
        returned = len(works)
        round_error = None
        already = str(offset) in rnd.get('pages', {})  # 本轮已记录的页被再次读取：正常续传
        if rnd.get('count') is None:
            rnd['count'] = count
        elif count != rnd.get('count'):
            round_error = '来源目录数量发生变化，请重新开始刷新'
        if round_error is None and returned == 0 and offset < count:
            round_error = '来源返回了空页，请重试'
        seen = list(rnd.get('seen', []))
        new_ids = [w['mbid'] for w in works if w['mbid'] not in set(seen)]
        if round_error is None and not already and not new_ids and offset + returned < count:
            round_error = '来源返回了重复内容，请重新开始刷新'
        total = count
        nxt = offset + returned if (round_error is None and offset + returned < total) else None
        complete = (round_error is None and offset + returned >= total
                    and len(set(seen)) + len(new_ids) == total)
        if round_error is None:
            rnd.setdefault('pages', {})[str(offset)] = returned
            rnd['seen'] = seen + new_ids
            rnd['ts'] = self._wall()
        page = self._page(mbid, rnd['id'], offset, works, returned, total, nxt,
                          complete, round_error, state)
        if complete:
            # 汇总本轮所有页的唯一作品；只有与来源 count 一致才宣称本轮完整
            merged = {}
            for k in sorted(rnd['pages'], key=int):
                entry = self._read_json_file(self.cache_dir / 'release-groups' / f'{mbid}.{k}.json')
                for w in (entry or {}).get('works', []):
                    if isinstance(w, dict) and is_uuid(w.get('mbid')): merged[w['mbid']] = w
            if len(merged) != total:
                page['complete'] = False
                page['roundError'] = '来源目录数量与读取结果不一致，请重新开始刷新'
            else:
                page['_all'] = list(merged.values())
        return page

    @staticmethod
    def _page(mbid, round_id, offset, works, returned, total, next_offset, complete, round_error, state):
        return {'artistMbid': mbid, 'roundId': round_id, 'offset': offset,
                'returned': returned, 'total': total, 'nextOffset': next_offset,
                'works': works, 'complete': complete, 'roundError': round_error,
                'sourceState': state}
