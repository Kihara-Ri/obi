"""Use the same cached public catalogue handlers as the Web and native pickers."""
from collections import Counter

from domain import ValidationError
from domain_reservations import _text, clean_item, picked_album
from server.catalog.lookup_cache import text_key
from server.operations.operation_refs import fields


def query(svc, name, **params):
    from server.catalog import catalog_queries
    from server.artists import SourceUnavailableError
    if name not in {'album_search', 'album_about', 'album_versions', 'catalog_artists', 'catalog_artist_works'}:
        raise ValidationError('不支持的目录查询')
    try:
        return getattr(catalog_queries, name)(svc, params)
    except SourceUnavailableError as exc:
        raise ValidationError('资料库暂时不可用') from exc


def identity(album):
    return text_key(album['artist']), text_key(album['title'])


def pick(hit):
    # Project only the public picker fields. The domain validator also supplies CAA.
    item = clean_item(dict(id='0' * 32, artist=hit['artist'], title=hit['title'],
                           albumId=hit['id'], source=hit['source'], year=hit.get('year'), cover=hit.get('cover')),
                      fresh=True)
    item.update(picked_album(item))
    return {k: item[k] for k in ('artist', 'title', 'albumId', 'source', 'year', 'cover') if k in item}


def choice(h, svc, hit):
    album = pick(hit)
    ref = svc.operation_refs.issue(h.operation_principal, 'album', album)
    return dict(album, candidate=ref, kind=hit.get('kind'))


def selected(h, svc, ref):
    return svc.operation_refs.read(h.operation_principal, 'album', ref)['value']


def search(h, svc, args):
    fields(args, ['text'])
    text = _text(args['text'], '搜索内容', 120, True)
    try:
        result = query(svc, 'album_search', text=text)
        return dict(candidates=[choice(h, svc, g) for g in result['albums']], sources=result['sources'],
                    status='found' if result['albums'] else
                    'unavailable' if any(v != 'none' for v in result['sources'].values()) else 'not_found')
    except (ValidationError, OSError):
        return dict(status='unavailable', candidates=[], sources={})


def works(svc, artist):
    result = query(svc, 'catalog_artists', text=artist)
    exact = [a for a in result['artists'] if text_key(a['name']) == text_key(artist)]
    if len(exact) != 1:
        return [], len(exact) > 1
    match, offset, groups = exact[0], 0, []
    while offset is not None:
        page = query(svc, 'catalog_artist_works', mbid=match['mbid'], offset=offset)
        if not page['works'] and offset < page['total']:
            raise ValidationError('作品目录不完整')
        for w in page['works']:
            if w.get('artistMbids') != [match['mbid']]:
                continue
            groups.append(dict(id=w['mbid'], title=w['title'], artist=match['name'], source='musicbrainz',
                               kind=w['category'], year=(w.get('firstReleaseDate') or '')[:4]))
        offset = page['nextOffset']
    return groups, False


def resolve(h, svc, args):
    fields(args, ['items'])
    items = args['items']
    if not isinstance(items, list) or not 1 <= len(items) <= 20:
        raise ValidationError('一次查询 1–20 张')
    for item in items:
        fields(item, ['artist', 'title'])
        for k in item: _text(item[k], k, 120, True)
    counts = Counter(identity(i)[0] for i in items)
    pages, cache, results = {}, {}, []
    for item in items:
        key = identity(item)
        artist = key[0]
        if key in cache:
            results.append(cache[key])
            continue
        if counts[artist] > 1 and artist not in pages:
            try:
                pages[artist] = works(svc, item['artist'])
            except (ValidationError, OSError):
                pages[artist] = ([], None)
        groups, ambiguous = pages.get(artist, ([], False))
        hits = [g for g in groups if identity(g) == key]
        if hits:
            candidates = [choice(h, svc, g) for g in hits]
            state = 'found'
        else:
            text = (item['artist'] + ' ' + item['title']).strip()
            lookup = search(h, svc, {'text': text if len(text) <= 120 else item['title']})
            candidates, state = lookup['candidates'], lookup['status']
        exact = [c for c in candidates if identity(c) == key]
        result = dict(query=item, candidates=candidates)
        if len(exact) == 1 and not ambiguous and not svc.wanted_review_all:
            result.update(status='matched', candidate=exact[0]['candidate'])
        elif candidates:
            result.update(status='ambiguous', choiceRequest={'albums': [c['candidate'] for c in candidates[:20]]})
        else:
            result.update(status='unavailable' if ambiguous is None else state)
        cache[key] = result
        results.append(result)
    return {'results': results}


def detail(h, svc, args):
    fields(args, ['candidate'], ['medium'])
    if args.get('medium', 'auto') not in ('auto', 'cd', 'vinyl'):
        raise ValidationError('介质不正确')
    album = selected(h, svc, args['candidate'])
    params = dict(id=album['albumId'], artist=album['artist'], title=album['title'])
    result = {'album': album}
    for key, extra in [('about', dict(source=album['source'])), ('versions', dict(medium=args.get('medium', 'auto')))]:
        try:
            result[key] = query(svc, 'album_' + key, **params, **extra)
        except (ValidationError, OSError):
            result[key] = {'status': 'unavailable'}
    return result
