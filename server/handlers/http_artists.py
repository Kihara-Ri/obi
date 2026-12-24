"""艺人及作品接口。"""
from server.catalog.catalog_queries import artists
from server.artists import SourceUnavailableError
from .http_params import query
from domain import ValidationError
from urllib.parse import urlsplit


def _unavailable(h, exc):
    h.send({'status': 'unavailable', 'error': str(exc)}, 503)


def api_artists_resolve(h, svc, body):
    try:
        h.send(artists(svc).resolve(body.get('artist', ''), body.get('searchName'),
                                    force=bool(body.get('force'))))
    except SourceUnavailableError as exc:
        _unavailable(h, exc)


def api_artists_bind(h, svc, body):
    try:
        binding = artists(svc).bind(body.get('artist', ''), body.get('artistMbid'),
                                    body.get('expectedArtistMbid'))
        h.send({'ok': True, 'binding': binding})
    except SourceUnavailableError as exc:
        _unavailable(h, exc)


def api_artists_profile(h, svc):
    q = query(h)
    try:
        h.send(artists(svc).profile(q.get('artist', ''), refresh=q.get('refresh') == '1'))
    except SourceUnavailableError as exc:
        h.send({'artist': q.get('artist', ''), 'status': 'unavailable', 'error': str(exc)}, 503)


def api_artists_catalog(h, svc):
    q = query(h)
    try:
        h.send(artists(svc).catalog(q.get('artist', ''), q.get('offset', 0),
                                    refresh=q.get('refresh') == '1', round_id=q.get('roundId')))
    except SourceUnavailableError as exc:
        h.send({'status': 'unavailable', 'error': str(exc)}, 503)


def api_artists_work_link(h, svc, body):
    try:
        link = artists(svc).work_link(body.get('artist', ''), body.get('recordId'),
                                      body.get('releaseGroupMbid'), body.get('expectedReleaseGroupMbid'),
                                      body.get('recordArtist', ''), body.get('recordTitle', ''))
        h.send({'ok': True, 'link': link})
    except SourceUnavailableError as exc:
        _unavailable(h, exc)


def api_artists_release_check(h, svc, body):
    """按副本发行版 ID 核对所属作品；只写艺人缓存，不写账本。"""
    h.send(artists(svc).check_releases(body.get('artist', '')))


def api_artists_work_unlink(h, svc, body):
    h.send({'ok': True, **artists(svc).work_unlink(body.get('recordId'),
                                                   body.get('expectedReleaseGroupMbid'))})


def api_artists_artwork(h, svc):
    """作品缩略封面：无图 404、临时失败 503；只有本地目录缓存里出现过的作品 ID 可取。"""
    try:
        result = artists(svc).artwork(urlsplit(h.path).path.split('/')[-1])
    except SourceUnavailableError as exc:
        return h.send({'error': str(exc)}, 503)
    if result is None: return h.send({'error': '暂无封面'}, 404)
    h.send(result['data'], mime=result['mime'], cache='private, max-age=2592000')


# ── POST：账本写操作（全部走 WRITE_LOCK）────────────────────────────
