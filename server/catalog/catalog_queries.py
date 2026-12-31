"""目录查询共用逻辑，返回业务数据。"""
import re
from .catalog_numbers import catalog_number_key, catalog_number_keys, catalog_number_text
from .partial_lookup import recall, remember
from server.inventory.record_release import release_catalog as releases
from domain import ValidationError, clean_medium


LOOKUP_DEADLINE = 20.0   # 秒：并发检索的总时限，到点没答复的来源不再等


def artists(svc):
    if svc.artists is None: raise ValidationError('艺人资料服务未启动，请重启 Obi')
    return svc.artists


def lookup_sources(svc, barcode, catno, exact, deadline=LOOKUP_DEADLINE, medium='cd', only=None):
    """同时查所有适用来源（条码：MusicBrainz / Discogs / Deezer / iTunes；编号：MusicBrainz / Discogs / NDL），总等待只取最慢的一个，
    且不超过 deadline 秒：到点仍没答复的来源记为超时、先返回已有结果；它的线程在后台跑完，结果进各来源缓存，下次直接命中。
    MusicBrainz 结果经 exact 精确过滤，其余来源本身只做精确匹配；再由 release_merge.merge 按条码 / 编号去重排序
    （日本 JAN 只影响顺序）。sources 如实列出每个来源的结果；全部来源都不可用才报错。
    only 指定一个来源时只重查它，其余沿用上次拿到的结果（server/catalog/partial_lookup）。"""
    import time
    from concurrent.futures import ThreadPoolExecutor, TimeoutError as Slow
    from .release_merge import merge
    catalog = releases(svc)
    jobs = [('musicbrainz', lambda: exact(catalog.catalog({'title': '', 'artist': '',
            'releaseInfo': {'barcode': barcode, 'catalogNumber': catno}}, medium)))] + catalog.backups(barcode, catno, medium)
    sources, found = {}, {}
    key = (barcode, catno, medium)
    if only is not None:
        if only not in [name for name, _ in jobs]: raise ValidationError('没有这个资料库')
        kept = recall(svc, key)
        if kept:
            found, sources = kept
            found.pop(only, None); sources.pop(only, None)
            # 上次没成功、这次也不重试的库保持原状
            jobs = [(name, job) for name, job in jobs if name == only]
    pool = ThreadPoolExecutor(max_workers=len(jobs))
    try:
        futures = [(name, pool.submit(job)) for name, job in jobs]
        until = time.monotonic() + deadline
        for name, future in futures:
            try:
                found[name] = future.result(timeout=max(0.0, until - time.monotonic()))
            except Slow:
                sources[name] = f'{int(deadline)} 秒内没有答复，已跳过'
                continue
            except ValidationError as exc:
                sources[name] = str(exc)
                continue
            sources[name] = 'found' if found[name] else 'none'
    finally:
        pool.shutdown(wait=False)   # 不等超时的来源
    remember(svc, key, found, sources)
    candidates = merge(found, barcode)
    if not candidates and all(v not in ('none', 'found') for v in sources.values()):
        raise ValidationError('发行资料库暂时不可用，请稍后重试（' + '；'.join(sources.values()) + '）')
    return candidates, sources

def retry_source(body):
    """请求里的 source：只重试这一个资料库；不带返回 None。"""
    source = body.get('source')
    if source is None or source == '': return None
    if not isinstance(source, str) or len(source) > 20: raise ValidationError('没有这个资料库')
    return source


def catalog_number_lookup(svc, body):
    """Catalog number search; exact label catalog-number required, not a title guess."""
    raw = body.get('catalogNumber', '')
    if not isinstance(raw, str) or not 2 <= len(raw.strip()) <= 80:
        raise ValidationError('请输入完整的唱片编号')
    number = raw.strip()
    if not re.fullmatch(r'[\w ./+\-]+', catalog_number_text(number)) or not catalog_number_key(number):
        raise ValidationError('唱片编号包含不支持的字符')
    # A release may have multiple labels; compare each independently.
    wanted = catalog_number_key(number)
    candidates, sources = lookup_sources(svc, '', number, lambda found: [item for item in found
        if wanted in catalog_number_keys(item.get('releaseInfo', {}).get('catalogNumber'))],
        medium=clean_medium(body.get('medium')), only=retry_source(body))
    exact = candidates
    return ({'catalogNumber': number, 'candidates': exact, 'sources': sources})


def album_search(svc, body):
    """查询页文字搜索：返回按专辑去重的结果（MusicBrainz release group，Discogs master 兜底）。"""
    from server.catalog.text_search import search_albums
    from server.catalog.lookup_cache import lookup_cache, text_key, DAY
    text = body.get('text', '')
    if not isinstance(text, str) or len(text) > 120: raise ValidationError('搜索内容不正确')
    # 搜过的词存盘 14 天；有来源失败的半截结果不存；来源不可用时退回上次结果
    found = lookup_cache(svc).get('album-search', text_key(text),
        lambda: dict(zip(('albums', 'sources'), search_albums(releases(svc), text))), 14 * DAY,
        keep=lambda r: all(v in ('found', 'none') for v in r['sources'].values()))
    groups, sources = found['albums'], found['sources']
    from server.catalog.group_covers import attach_covers
    attach_covers(svc.covers, groups)
    return ({'text': text.strip(), 'albums': groups, 'sources': sources})


def catalog_artists(svc, body):
    """找专辑按艺人找：艺人候选 + 名字完全一致的那位（不要求在库里）。"""
    from server.artists.artist_browse import search_artists
    from server.catalog.lookup_cache import lookup_cache, text_key, DAY
    text = body.get('text', '')
    return (lookup_cache(svc).get('artist-search', text_key(text), lambda: search_artists(artists(svc), text), 30 * DAY)
               if isinstance(text, str) and text.strip() else search_artists(artists(svc), text))


def catalog_artist_works(svc, body):
    """找专辑按艺人找：按 MusicBrainz 艺人编号分页读作品。"""
    from server.artists.artist_browse import browse_works
    return (browse_works(artists(svc), body.get('mbid'), body.get('offset', 0)))


def album_versions(svc, body):
    """展开一张专辑：列出它所选介质的版本（与条码检索同形的候选）；带上专辑名 / 艺人时并入 Discogs 同一张专辑的版本。"""
    from server.catalog.text_search import group_versions
    title, artist = body.get('title', ''), body.get('artist', '')
    if not isinstance(title, str) or not isinstance(artist, str) or len(title) > 200 or len(artist) > 200: title = artist = ''
    from server.catalog.lookup_cache import lookup_cache, DAY
    ident, medium = body.get('id', ''), clean_medium(body.get('medium'))
    fetch = lambda: group_versions(releases(svc), ident, title.strip(), artist.strip(), medium)
    # 一张专辑的版本列表存盘 14 天；空列表多半是一时异常，不存
    return ({'candidates': lookup_cache(svc).get('versions', '|'.join([str(ident), title.strip(), artist.strip(), str(medium)]),
                                                fetch, 14 * DAY, keep=bool) if isinstance(ident, str) and ident else fetch()})


def album_about(svc, body):
    """展开一张专辑：风格、评分、维基百科简介（server/album_about）。完整结果存盘 30 天，来源不可用时退回上次的。"""
    from server.catalog.album_about import album_about
    from server.catalog.lookup_cache import lookup_cache, DAY
    source, ident = body.get('source', ''), body.get('id', '')
    title, artist = body.get('title', ''), body.get('artist', '')
    if not all(isinstance(v, str) and len(v) <= 200 for v in (source, ident, title, artist)) or not ident:
        raise ValidationError('专辑信息不正确')
    fetch = lambda: album_about(artists(svc).mb, source, ident, title.strip(), artist.strip())
    return (lookup_cache(svc).get('album-about', '|'.join([source, ident]), fetch, 30 * DAY, keep=lambda v: v.get('complete')))
