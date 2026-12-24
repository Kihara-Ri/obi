"""艺人身份解析与本地发行证据。"""
import hashlib
import json
from domain import ValidationError, ConflictError
from musicbrainz import SourceUnavailable, SourceNotFound, BudgetExceeded, BadSource, is_uuid, lucene_quote
from .rules import AMBIGUOUS_TTL, MAX_TITLE_PROBES, MISS_TTL, SEARCH_LIMIT, SourceUnavailableError, strict_key


class IdentityResolution:
    # ── 身份解析 ──
    def resolve(self, artist, search_name=None, force=False):
        name = self._check_artist(artist)
        binding = self._binding(name)
        if binding and not force:  # 已有绑定直接使用，不重复搜索名称；更换艺人走 force
            return {'status': 'resolved', 'artist': name, 'binding': binding,
                    'candidates': [], 'evidenceComplete': True, 'searchCount': None}
        if search_name is None and not force:
            credit = self._release_credit(name)
            if credit: return self._resolve_candidate(name, credit, 'release-credit', True, 0)
        query = search_name if search_name is not None else name
        if not isinstance(query, str) or not 1 <= len(query.strip()) <= 500:
            raise ValidationError('搜索名称不正确')
        query = query.strip()
        titles = []
        for record in self._records_of(name):
            title = strict_key(record.get('title', ''))
            if title and title not in titles: titles.append(title)
        title_context = hashlib.sha256(json.dumps(sorted(titles), ensure_ascii=False).encode()).hexdigest()
        miss_path = self.cache_dir / 'miss' / (hashlib.sha256(strict_key(query).encode()).hexdigest()[:20] + '.json')
        miss = self._read_json_file(miss_path)
        if miss and not force and not self._binding(name):  # force=更换艺人：始终重新解析
            # 未命中/同名候选的解析成果短期复用（后台预取的热身成果）；一有绑定立即失效
            if miss.get('status') == 'not_found' and self._fresh(miss, MISS_TTL):
                return {'status': 'not_found', 'artist': name, 'candidates': [],
                        'evidenceComplete': True, 'searchCount': 0}
            if miss.get('status') == 'ambiguous' and self._fresh(miss, AMBIGUOUS_TTL):
                cached = dict(miss.get('result') or {}, artist=name)
                rows = cached.get('candidates') or []
                if isinstance(rows, list) and len(rows) == 1 and isinstance(rows[0], dict) and is_uuid(rows[0].get('mbid')):
                    return self._resolve_candidate(name, rows[0], 'single',
                                                   cached.get('evidenceComplete', False), cached.get('searchCount'))
                if miss.get('policy') == 'single-or-work-v2' and miss.get('titleContext') == title_context and rows:
                    return cached
        deadline = self._clock() + self.resolve_budget
        try:
            search = self._single('search:' + strict_key(query),
                                  lambda: self.mb.get('artist', {'query': 'artist:' + lucene_quote(query),
                                                                 'fmt': 'json', 'limit': SEARCH_LIMIT},
                                                     budget=deadline - self._clock()))
        except (SourceUnavailable, BadSource) as exc:
            raise SourceUnavailableError(str(exc)) from None
        raw = [a for a in search.get('artists', []) if isinstance(a, dict)]
        search_count = search.get('count')
        complete = isinstance(search_count, int) and search_count <= len(raw)
        target = strict_key(name)
        candidates = []
        seen_ids = set()
        for a in raw:
            gid = a.get('id')
            if not is_uuid(gid) or gid in seen_ids: continue
            seen_ids.add(gid)
            names = [a.get('name', '')] + [al.get('name', '') for al in a.get('aliases', []) if isinstance(al, dict)]
            candidates.append({'mbid': gid, 'name': str(a.get('name', '')), 'aliases': [],
                               'type': a.get('type') or None,
                               'area': (a.get('area') or {}).get('name') or a.get('country') or None,
                               'disambiguation': a.get('disambiguation') or None, 'score': a.get('score'),
                               'hasEvidence': None,
                               'strict': any(n and strict_key(n) == target for n in names)})
        expected = binding['artistMbid'] if binding and force else None
        if len(candidates) == 1:
            # 用户规则：唯一候选直接采用；本地艺人字段保持原样。
            return self._resolve_candidate(name, candidates[0], 'single', complete,
                                           search_count, expected)
        # 多候选用本地专辑反查全部返回的身份，不依赖名字是否严格相同。
        # 同名候选共享查询结果，但分别验证作品标题和 artist-credit 的 MBID。
        probe_cache = {}
        evidence = {}
        for c in candidates:
            evidence[c['mbid']] = (self._title_evidence(c['mbid'], c['name'], titles,
                                                      deadline, probe_cache) if titles else False)
            if evidence[c['mbid']] is None: complete = False
        winners = [c for c in candidates if evidence.get(c['mbid']) is True]
        if len(winners) == 1 and all(v is not None for v in evidence.values()):
            return self._resolve_candidate(name, winners[0], 'corroborated', complete,
                                           search_count, expected)
        if not candidates:
            # 名称未命中只缓存 1 小时；证据核对不完整时不缓存，避免把失败当「无此艺人」
            if complete:
                self._write_json_file(miss_path, {'query': query, 'ts': self._wall(), 'status': 'not_found'})
            return {'status': 'not_found', 'artist': name, 'candidates': [],
                    'evidenceComplete': complete, 'searchCount': search_count}
        for c in candidates:
            c['hasEvidence'] = evidence.get(c['mbid'])
        result = {'status': 'ambiguous', 'artist': name, 'candidates': candidates,
                  'evidenceComplete': complete, 'searchCount': search_count}
        # 短缓存（不含 searchCount 之外的易变上下文）；绑定后由绑定短路覆盖
        self._write_json_file(miss_path, {'query': query, 'ts': self._wall(),
                                          'status': 'ambiguous', 'policy': 'single-or-work-v2',
                                          'titleContext': title_context, 'result': result})
        return result

    def _release_credit(self, name):
        """库里这位艺人的专辑若已确认 MusicBrainz 发行版，且该版 artist-credit 的署名恰是这个名字
        （如日版署名「ピンク・フロイド」→ 艺人 Pink Floyd），直接取 credit 里的艺人身份，不靠名字搜索。
        只认唯一身份；任何来源错误都回落到名称搜索。"""
        found = {}
        target = strict_key(name)
        for record in self._records_of(name):
            rid = (record.get('releaseInfo') or {}).get('musicBrainzReleaseId')
            if not is_uuid(rid): continue
            try:
                data = self._single('release-credit:' + rid, lambda rid=rid: self.mb.get(
                    'release/' + rid, {'inc': 'artist-credits', 'fmt': 'json'}))
            except (SourceUnavailable, BadSource, SourceNotFound):
                continue
            for c in data.get('artist-credit', []) if isinstance(data, dict) else []:
                a = c.get('artist') if isinstance(c, dict) else None
                if isinstance(a, dict) and is_uuid(a.get('id')) and target in (
                        strict_key(c.get('name', '')), strict_key(a.get('name', ''))):
                    found[a['id']] = str(a.get('name') or name)
            if len(found) > 1: return None
        return ({'mbid': next(iter(found)), 'name': next(iter(found.values()))}) if len(found) == 1 else None

    def _resolve_candidate(self, name, candidate, method, complete, search_count, expected=None):
        try:
            with self.write_lock:
                binding = self.store.bind_artist_identity(name, candidate['mbid'],
                                                          candidate['name'] or name, method, expected)
        except ConflictError:
            binding = self._binding(name)  # 搜索期间身份被修改：保留后来确认的结果
        return {'status': 'resolved', 'artist': name, 'binding': binding,
                'candidates': [], 'evidenceComplete': complete, 'searchCount': search_count}

    def _title_evidence(self, mbid, artist_hint, titles, deadline, cache):
        """本地标题（+候选艺人名提高召回）检索 release-group，客户端核对返回的
        artist-credit——查询带 artist 词只影响召回，证据仍以返回的 credit 为准。
        同名候选的探测查询相同：结果按 (艺人名, 标题) 共享，各自核对自己的 MBID。"""
        for title in titles[:MAX_TITLE_PROBES]:
            key = (strict_key(artist_hint), title)
            if key not in cache:
                try:
                    data = self.mb.get('release-group', {'query': 'releasegroup:' + lucene_quote(title)
                                                         + ' AND artist:' + lucene_quote(artist_hint),
                                                         'fmt': 'json', 'limit': 10},
                                       budget=deadline - self._clock())
                    groups = data.get('release-groups', []) if isinstance(data, dict) else []
                    cache[key] = [(strict_key(g.get('title', '')),
                                   [c['artist']['id'] for c in g.get('artist-credit', [])
                                    if isinstance(c, dict) and isinstance(c.get('artist'), dict)])
                                  for g in groups if isinstance(g, dict)]
                except BudgetExceeded:
                    cache[key] = None
                except (SourceUnavailable, BadSource):
                    cache[key] = None
            rows = cache[key]
            if rows is None: return None
            for t, credit_ids in rows:
                if t == title and mbid in credit_ids: return True
        return False
