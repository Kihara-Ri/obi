"""Resolve catalogue art before taking the ledger write lock. Never infer an edition."""
import logging
import re
from concurrent.futures import ThreadPoolExecutor, wait

from covers import normalized
from domain import ValidationError
from domain_reservations import picked_album, _text
from server.cover_store import source

_WORKERS = ThreadPoolExecutor(max_workers=2, thread_name_prefix='wanted-art')
_FRONT = re.compile(r'https://coverartarchive\.org/release/([a-f0-9-]{36})/\d+(?:-\d+)?\.\w+')


def _match(item, candidate):
    if not candidate.get('exact'): return False
    for key in ('artist', 'title'):
        name = normalized(item[key])
        if not name or normalized(candidate[key]) != name: return False
    year = item.get('year')
    return not year or str(candidate.get('year')) == year


def _resolve(svc, item):
    candidates = svc.covers.search(item['title'], item['artist'])['candidates']
    matches = [c for c in candidates if _match(item, c)]
    for provider in ('MusicBrainz / Cover Art Archive', 'iTunes'):
        urls = {c['thumbnail'] for c in matches if c.get('provider') == provider}
        if len(urls) > 1: return None
        if not urls: continue
        url = urls.pop()
        # Archive thumbnail filenames are not allowed proxy paths. Keep the release ID.
        if m := _FRONT.fullmatch(url):
            url = f'https://coverartarchive.org/release/{m[1]}/front-500'
        try:
            if len(url) <= 500 and svc.cover_store.get(source(url)):
                return url
        except (ValidationError, ValueError, OSError):
            continue
    return None


def enrich(svc, items, timeout=12):
    """Only touch request-local copies. A late search can warm cache, never edit a row."""
    jobs = {}
    for item in items:
        if not isinstance(item, dict) or not item.get('albumId') or item.get('cover'): continue
        album = picked_album(item)
        if album.get('cover'):
            item['cover'] = album['cover']
            continue
        if not getattr(svc, 'covers', None) or not getattr(svc, 'cover_store', None): continue
        artist, title = (_text(item.get(k), k, 200) for k in ('artist', 'title'))
        if artist and title:
            key = (album['albumId'], artist, title, album.get('year'))
            jobs.setdefault(key, []).append(item)
    if not jobs: return
    tasks = {_WORKERS.submit(_resolve, svc, dict(group[0])): group for group in jobs.values()}
    done, pending = wait(tasks, timeout=timeout)
    for future in pending: future.cancel()
    for future in done:
        try:
            url = future.result()
        except Exception:
            logging.getLogger(__name__).warning('委托目录图查询失败，保留空值供重试')
            continue
        if url:
            for item in tasks[future]: item['cover'] = url


def incoming(body):
    if body.get('action') in ('new_order', 'add_items'):
        return body['items'] if isinstance(body.get('items'), list) else []
    if body.get('action') == 'save_item':
        item = body.get('item')
        if isinstance(item, dict) and not item.get('id'): return [item]
    return []
