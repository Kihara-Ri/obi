"""A single read-only snapshot of CD album identities, including unpriced copies."""
import re
from collections import Counter

from domain import ValidationError, release_medium
from server.auth.agent_auth import scope_guard

authorize_cd_catalog = scope_guard('collection:list', '全库 CD 目录')
_SAVED_COVER = re.compile(r'/api/cover/[0-9a-f]{16}\.(jpg|png|webp)')


def cd_catalog(store):
    entities, membership, records = store.album_catalog_snapshot()
    groups = {}
    for record in records:
        info = record.get('releaseInfo') or {}
        medium = release_medium(info)
        if record['status'] == 'trash' or record.get('vinyl') or medium not in ('cd', ''):
            continue
        aid = membership[record['id']]
        groups.setdefault(aid, []).append((record, info, not medium))
    albums = []
    for aid, copies in groups.items():
        entity = entities[aid]
        names = sorted({(r['artist'], r['title']) for r, _, _ in copies})
        years = {int(r['releaseYear']) for r, _, _ in copies
                 if str(r.get('releaseYear') or '').isascii() and str(r.get('releaseYear') or '').isdigit()
                 and len(str(r['releaseYear'])) == 4}
        covers = Counter(r['cover'] for r, _, _ in copies
                         if isinstance(r.get('cover'), str) and _SAVED_COVER.fullmatch(r['cover']))
        cover_path = min(covers, key=lambda path: (-covers[path], path), default=None)
        albums.append({
            'id': aid, 'artist': entity['artist'], 'title': entity['title'],
            'year': next(iter(years)) if len(years) == 1 else None,
            'releaseGroupId': entity.get('musicBrainzReleaseGroupId') or None,
            'names': [{'artist': name, 'title': title} for name, title in names],
            'catalogNumbers': sorted({i['catalogNumber'] for _, i, _ in copies if i.get('catalogNumber')}),
            'barcodes': sorted({i['barcode'] for _, i, _ in copies if i.get('barcode')}),
            'copies': len(copies), 'defaultedCopies': sum(assumed for _, _, assumed in copies),
            'coverPath': cover_path,
        })
    albums.sort(key=lambda a: (a['artist'].casefold(), a['title'].casefold(), a['id']))
    return {'schemaVersion': 1, 'totalAlbums': len(albums), 'totalCopies': sum(a['copies'] for a in albums),
            'defaultedCopies': sum(a['defaultedCopies'] for a in albums), 'albums': albums}


def api_cd_catalog(h, svc):
    from server.handlers.http_params import query
    h.send(album_list(svc, query(h)))


def album_list(svc, params):
    if params:
        raise ValidationError('全库 CD 目录不接受筛选参数')
    return cd_catalog(svc.store)
