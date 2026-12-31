"""条码与发行目录 HTTP 适配。"""
import re
from server.catalog import catalog_queries
from server.artists import SourceUnavailableError
from .http_artists import _unavailable
from .http_params import query
from server.catalog.local_barcode import local_barcode_candidates
from server.inventory.record_release import release_catalog as releases, verify_barcode_release
from domain import ValidationError, clean_medium


def api_release(h, svc):
    from server.catalog.lookup_cache import lookup_cache, DAY
    q = query(h)
    ident, medium = q.get('id'), clean_medium(q.get('medium'), None)
    fetch = lambda: releases(svc).release_details(ident, medium)
    # 发行版资料几乎不变：按 编号|介质 存盘 90 天，来源失败时用存下的（介质不符照常报错，不会被存下）
    h.send({'releaseInfo': lookup_cache(svc).get('release', f'{ident}|{medium}', fetch, 90 * DAY)
            if isinstance(ident, str) and ident else fetch()})


def api_barcode_lookup(h, svc, body):
    """精确条码检索所选介质，auto 查全部；自动和 CD 查询也并发查 Deezer / iTunes。"""
    barcode = body.get('barcode', '')
    from twins import clean_barcode
    barcode = clean_barcode(barcode)
    if not barcode: raise ValidationError('请输入完整的条形码')
    medium = clean_medium(body.get('medium'))
    local = local_barcode_candidates(getattr(svc, 'store', None), barcode, medium)
    if local:
        candidates, sources = local, {'local': 'found'}
    else:
        candidates, sources = catalog_queries.lookup_sources(svc, barcode, '', lambda found: [c for c in found if c['identifierMatch']
            and re.sub(r'\D', '', c['releaseInfo'].get('barcode', '')).lstrip('0') == barcode.lstrip('0')],
            medium=medium, only=catalog_queries.retry_source(body))
    candidates = [{**c, 'releaseInfo': {**c['releaseInfo'], 'barcode': barcode}} for c in candidates]
    h.send({'barcode': barcode, 'candidates': candidates, 'sources': sources})


def api_verify_barcode(h, svc, body):
    from twins import clean_barcode
    barcode, release_id = clean_barcode(body.get('barcode')), body.get('releaseId')
    if barcode and isinstance(release_id, str) and release_id.startswith('ndl-'):
        if any(c['id'] == release_id for c in local_barcode_candidates(getattr(svc, 'store', None), barcode)):
            return h.send({'barcode': barcode, 'releaseId': release_id, 'valid': True, 'barcodeConfirmedByUser': '1'})
    h.send(verify_barcode_release(svc, barcode, release_id))


def api_catalog_number_lookup(h, svc, body):
    h.send(catalog_queries.catalog_number_lookup(svc, body))


def api_album_search(h, svc, body):
    h.send(catalog_queries.album_search(svc, body))


def api_catalog_artists(h, svc, body):
    try:
        h.send(catalog_queries.catalog_artists(svc, body))
    except SourceUnavailableError as exc:
        _unavailable(h, exc)


def api_catalog_artist_works(h, svc, body):
    try:
        h.send(catalog_queries.catalog_artist_works(svc, body))
    except SourceUnavailableError as exc:
        _unavailable(h, exc)


def api_album_versions(h, svc, body):
    h.send(catalog_queries.album_versions(svc, body))


def api_album_about(h, svc, body):
    h.send(catalog_queries.album_about(svc, body))
