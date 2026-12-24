"""找专辑的「按艺人找」：不要求艺人在库里、也不绑定身份，只按 MusicBrainz 艺人编号浏览作品。

search_artists：按名字搜艺人候选；名字（或别名）与查询完全一致（忽略大小写与开头的 The）记为 exact，
前端据此直接进入该艺人的作品。browse_works：按页读取艺人的 release group，与艺人目录共用
artist-cache/release-groups/ 页缓存，所以作品封面同样经 /api/artists/artwork/<mbid> 取得。
网络只经 ArtistService 持有的 MusicBrainzClient（共用节流）；来源失败映射为 SourceUnavailableError（503）。
"""
from domain import ValidationError
from musicbrainz import SourceUnavailable, RateLimited, BadSource, is_uuid, lucene_quote
from storage import now
from server.artists import (SourceUnavailableError, PAGE_LIMIT, PROFILE_TTL, strict_key, normalize_work)

ARTIST_LIMIT = 8
MAX_OFFSET = 5000
COOLDOWN_WAIT = 8.0   # 资料库限流时累计最多等这么久再放弃（与查询页搜索、后台预取共用节流）


def _bare(name):
    key = strict_key(name)
    return key[4:] if key.startswith('the ') else key


def _get(service, key, path, params):
    """经共用客户端请求；遇到限流冷却就等它结束再试，累计最多等 COOLDOWN_WAIT 秒，超出才报不可用。
    MusicBrainz 全站繁忙时常连续回 503（retry-after: 1），只重试一次不够（2026-12-08 用户：艺人搜索有时不可用）。"""
    fetch = lambda: service._single(key, lambda: service.mb.get(path, params))
    waited = 0.0
    while True:
        try:
            return fetch()
        except RateLimited:
            wait = service.mb.cooldown_remaining() + 0.2
            if waited + wait > COOLDOWN_WAIT: raise
            service._sleep(wait)
            waited += wait


def search_artists(service, text):
    query = text.strip() if isinstance(text, str) else ''
    if not query or len(query) > 120: raise ValidationError('搜索内容不正确')
    try:
        data = _get(service, 'browse-artist:' + strict_key(query), 'artist',
                    {'query': 'artist:' + lucene_quote(query), 'fmt': 'json', 'limit': ARTIST_LIMIT})
    except (SourceUnavailable, BadSource) as exc:
        raise SourceUnavailableError(str(exc)) from None
    target = _bare(query)
    artists, exact = [], None
    for a in (data or {}).get('artists', []) if isinstance(data, dict) else []:
        if not isinstance(a, dict) or not is_uuid(a.get('id')): continue
        names = [a.get('name', '')] + [al.get('name', '') for al in a.get('aliases', []) if isinstance(al, dict)]
        if exact is None and target and any(n and _bare(n) == target for n in names): exact = a['id']
        artists.append({'mbid': a['id'], 'name': str(a.get('name', '')), 'type': a.get('type') or None,
                        'area': (a.get('area') or {}).get('name') or None,
                        'disambiguation': a.get('disambiguation') or None,
                        'score': a.get('score') if isinstance(a.get('score'), int) else None})
    return {'text': query, 'artists': artists, 'exact': exact}


def browse_works(service, mbid, offset=0):
    if not is_uuid(mbid): raise ValidationError('艺人编号不正确')
    try:
        offset = int(offset)
    except (TypeError, ValueError):
        raise ValidationError('分页位置不正确') from None
    if offset < 0 or offset > MAX_OFFSET: raise ValidationError('分页位置不正确')
    path = service.cache_dir / 'release-groups' / f'{mbid}.{offset}.json'
    cached = service._read_json_file(path)
    usable = cached if cached and isinstance(cached.get('count'), int) and isinstance(cached.get('works'), list) else None
    if usable is None or not service._fresh(usable, PROFILE_TTL):
        try:
            usable = _fetch_page(service, mbid, offset, path)
        except (SourceUnavailable, BadSource) as exc:
            if usable is None: raise SourceUnavailableError(str(exc)) from None
    works = [w for w in usable['works'] if isinstance(w, dict)]
    end = offset + len(works)
    return {'artistMbid': mbid, 'offset': offset, 'total': usable['count'], 'works': works,
            'nextOffset': end if works and end < usable['count'] else None}


def _fetch_page(service, mbid, offset, path):
    data = _get(service, f'browse-rg:{mbid}:{offset}', 'release-group',
                {'artist': mbid, 'inc': 'artist-credits', 'release-group-status': 'website-default',
                 'limit': PAGE_LIMIT, 'offset': offset, 'fmt': 'json'})
    count = data.get('release-group-count', data.get('count')) if isinstance(data, dict) else None
    groups = data.get('release-groups') if isinstance(data, dict) else None
    if not isinstance(count, int) or not isinstance(groups, list):
        raise BadSource('资料库返回了无法读取的目录')
    works = [w for w in (normalize_work(g) for g in groups if isinstance(g, dict)) if w]
    page = {'fetchedAt': now(), 'ts': service._wall(), 'count': count, 'works': works}
    # 空页可能是瞬时异常：不写入长期缓存（与艺人目录同口径）
    if works or offset >= count:
        service._write_json_file(path, page)
        with service._known_lock: service._known = None   # 新作品进入封面白名单
    return page
