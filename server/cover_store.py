"""Regenerable artwork cache. No record or credential data, separate from saved covers."""
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
from hashlib import sha256
from pathlib import Path
import re
import sqlite3
import threading
import time
from urllib.parse import parse_qs, urlsplit
from urllib.error import HTTPError

from covers import artwork_url
from domain import ValidationError
from .artists import _image_ext

DAY = 86400
LIMIT = 500 * 1024 * 1024


def source(url):
    if not isinstance(url, str) or len(url) > 2048 or re.search(r'[\s\\#]', url):
        raise ValidationError('无效的封面地址')
    p = urlsplit(artwork_url(url))
    if p.hostname == 'coverartarchive.org':
        valid = re.fullmatch(r'/(release-group|release)/[a-fA-F0-9-]{36}/front(?:-250|-500|-1200)?', p.path)
    elif p.hostname.endswith('.mzstatic.com'):
        valid = p.path.startswith('/image/')
    elif p.hostname.endswith('.bcbits.com'):
        valid = p.path.startswith('/img/')
    elif p.hostname.endswith('.dzcdn.net'):
        valid = p.path.startswith('/images/cover/')
    else:
        valid = p.path.startswith(('/download/mbid-', '/items/mbid-')) or '/items/mbid-' in p.path
    if not valid or '..' in p.path or re.search(r'%2[ef]|%5c', p.path, re.I):
        raise ValidationError('不是支持的封面路径')
    return url


class CoverStore:
    def __init__(self, root, read):
        self.path = Path(root) / 'artwork-cache' / 'index.sqlite3'
        self.read = read
        self.locks = [threading.Lock() for _ in range(67)]
        self.guard = threading.Lock()
        self.pending = set()
        self.retry = {}
        self.pool = ThreadPoolExecutor(max_workers=2, thread_name_prefix='cover')
        self.ready = False

    def connect(self):
        with self.guard:
            if not self.ready:
                self.path.parent.mkdir(parents=True, exist_ok=True)
                with closing(sqlite3.connect(self.path)) as db, db:
                    db.executescript("""
                        CREATE TABLE IF NOT EXISTS images(hash TEXT PRIMARY KEY, data BLOB);
                        CREATE TABLE IF NOT EXISTS refs(key TEXT PRIMARY KEY, hash TEXT, saved REAL, used REAL);
                        CREATE INDEX IF NOT EXISTS recent ON refs(used);
                        CREATE INDEX IF NOT EXISTS content ON refs(hash);
                    """)
                self.ready = True
        return sqlite3.connect(self.path, timeout=5)

    def save(self, key, data, now):
        digest = sha256(data).hexdigest() if data else None
        with closing(self.connect()) as db, db:
            if data:
                db.execute('INSERT OR IGNORE INTO images VALUES(?,?)', (digest, data))
            db.execute('INSERT OR REPLACE INTO refs VALUES(?,?,?,?)', (key, digest, now, now))
            db.execute('DELETE FROM refs WHERE hash IS NULL AND saved<?', (now - DAY,))
            db.execute('DELETE FROM images WHERE hash NOT IN (SELECT hash FROM refs WHERE hash IS NOT NULL)')
            total = db.execute('SELECT coalesce(sum(length(data)),0) FROM images').fetchone()[0]
            while total > LIMIT:
                h, size = db.execute('SELECT hash,length(data) FROM images JOIN refs USING(hash) '
                                     'GROUP BY hash ORDER BY max(used) LIMIT 1').fetchone()
                db.execute('DELETE FROM refs WHERE hash=?', (h,))
                db.execute('DELETE FROM images WHERE hash=?', (h,))
                total -= size

    def get(self, url, refresh=False):
        key = sha256(source(url).encode()).hexdigest()
        with self.locks[int(key[:8], 16) % len(self.locks)]:
            now = time.time()
            try:
                with closing(self.connect()) as db, db:
                    row = db.execute('SELECT saved,used,data FROM refs LEFT JOIN images USING(hash) WHERE key=?',
                                     (key,)).fetchone()
                    if row and now - row[1] > 3600:
                        db.execute('UPDATE refs SET used=? WHERE key=?', (now, key))
            except (OSError, sqlite3.Error):
                row = None
            if row and row[2]:
                if now - row[0] < 30 * DAY: return row[2]
                if not refresh:
                    self.enqueue(url)
                    return row[2]
            elif row and now - row[0] < DAY: return None
            if self.retry.get(key, 0) > now:
                if row and row[2]: return row[2]
                raise ValidationError('稍后重试')
            try:
                data = self.read(url, 8 * 1024 * 1024)
                if data == b'{}' and urlsplit(url).hostname == 'coverartarchive.org': data = None
                else: _image_ext(data)
            except ValidationError as exc:
                if isinstance(exc.__cause__, HTTPError) and exc.__cause__.code == 404:
                    data = None
                else:
                    if len(self.retry) > 1024: self.retry.clear()
                    self.retry[key] = now + 60
                    if row and row[2]: return row[2]
                    raise
            if not data and row and row[2]:
                self.retry[key] = now + DAY
                return row[2]
            try: self.save(key, data, now)
            except (OSError, sqlite3.Error): pass
            return data

    def enqueue(self, url):
        def work():
            try: self.get(url, refresh=True)
            finally:
                with self.guard: self.pending.discard(url)
        with self.guard:
            if url in self.pending or len(self.pending) >= 256: return
            self.pending.add(url)
        self.pool.submit(work)


def warm(svc, items):
    cache = getattr(svc, 'cover_store', None)
    if cache is None: return
    for item in items or []:
        if not isinstance(item, dict): continue
        url = item.get('cover')
        if not url and item.get('source') == 'musicbrainz':
            url = f"https://coverartarchive.org/release-group/{item.get('albumId')}/front-250"
        if url:
            try: cache.enqueue(source(url))
            except (ValueError, ValidationError, RuntimeError): pass


def api_artwork(h, svc):
    url = source(parse_qs(urlsplit(h.path).query).get('url', [''])[0])
    if not svc.cover_store: return h.send({'error': '未启用封面缓存'}, 503)
    try: data = svc.cover_store.get(url, refresh=True)
    except ValidationError: return h.send({'error': '封面暂不可用'}, 503)
    if not data: return h.send({'error': '暂无封面'}, 404)
    h.send(data, mime=_image_ext(data)[1])
