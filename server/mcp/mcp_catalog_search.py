"""实体检索沿用作品页缓存和精确的 Discogs master 兜底，不能把限流报成参数错误。"""
from domain import ValidationError
from server.catalog.lookup_cache import text_key
from .mcp_errors import ToolError, error
from server.catalog.text_search import _discogs_master
from server.reservations.wanted_catalog import query


def by_title(svc, cat, args, medium):
    artist, title = args['artist'].strip(), args['title'].strip()
    if not artist or not title:
        raise ValidationError('请提供艺人和专辑名')
    try:
        rows = cat.catalog(dict(args, releaseInfo={}), medium)
        if rows:
            return rows, {'musicbrainz': 'found'}
        sources = {'musicbrainz': 'empty'}
    except (ValidationError, OSError):
        sources = {'musicbrainz': 'unavailable'}

    def versions(ident):
        found = query(svc, 'album_versions', id=ident, artist=artist, title=title, medium=medium)
        return [dict(r, artist=r.get('artist') or artist) for r in found['candidates']]

    if cat.discogs and cat.discogs.searchable:
        try:
            master = _discogs_master(cat.discogs, title, artist)
            rows = versions(f'discogs-m{master}') if master else []
            sources['discogs'] = 'found' if rows else 'empty'
            if rows:
                return rows, sources
        except (ValidationError, OSError):
            sources['discogs'] = 'unavailable'
    try:
        groups = query(svc, 'album_search', text=f'{artist} {title}')['albums']
        exact = [g for g in groups if text_key(g['artist']) == text_key(artist)
                 and text_key(g['title']) == text_key(title)]
        rows = versions(exact[0]['id']) if len(exact) == 1 else []
        sources['groupVersions'] = 'found' if rows else 'empty'
        if rows:
            return rows, sources
    except (ValidationError, OSError):
        sources['groupVersions'] = 'unavailable'
    if 'unavailable' in sources.values():
        raise ToolError(error('catalog_unavailable', '发行目录暂不可用，未确认是否有实体版', sources=sources))
    return [], sources
