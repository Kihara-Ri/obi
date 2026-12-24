"""搜索过的资料长期存盘：找专辑 / 查询页的专辑文字搜索、艺人搜索、专辑版本、发行版详情（曲目）。

每条结果一个 JSON 文件，放在数据目录的 lookup-cache/<种类>/ 下（和 artist-cache 一样可随时删掉重建，不进备份）。
- 新鲜期内直接返回，不碰网络：同一个词、同一张专辑再看是瞬间的。
- 过了新鲜期先去来源取新的；来源失败（限流、超时、断网）时退回上次存下的结果，只有从没存过才报错。
- keep 决定哪些结果值得存：有来源失败的半截结果不存，免得把一时的残缺当成长期答案。
文件数到上限时按修改时间删掉最旧的一批。
"""
import hashlib
import json
import os
import threading
import time
import unicodedata
import uuid
from pathlib import Path

DAY = 86400
MAX_FILES = 4000          # 每个种类最多存这么多条，满了删最旧的 1/10


def text_key(text):
    """搜索词的缓存键：全角半角统一、忽略大小写与多余空格。"""
    return ' '.join(unicodedata.normalize('NFKC', str(text or '')).casefold().split())


class LookupCache:
    def __init__(self, root, wall=time.time):
        self.root = Path(root)
        self._wall = wall
        self._lock = threading.Lock()

    def _path(self, kind, key):
        return self.root / kind / (hashlib.sha256(key.encode('utf-8')).hexdigest()[:24] + '.json')

    def read(self, kind, key):
        try:
            entry = json.loads(self._path(kind, key).read_text(encoding='utf-8'))
        except (OSError, ValueError, UnicodeError):
            return None   # 没有或损坏：按缺失处理
        return entry if isinstance(entry, dict) and entry.get('key') == key and 'value' in entry else None

    def write(self, kind, key, value):
        path = self._path(kind, key)
        try:
            path.parent.mkdir(parents=True, exist_ok=True)
            tmp = path.with_name(f'{path.name}.{uuid.uuid4().hex}.tmp')
            tmp.write_text(json.dumps({'key': key, 'ts': self._wall(), 'value': value}, ensure_ascii=False), encoding='utf-8')
            tmp.replace(path)
            self._trim(path.parent)
        except OSError:
            pass   # 写不进去不影响这次结果

    def _trim(self, folder):
        with self._lock:
            files = [f for f in os.scandir(folder) if f.name.endswith('.json')]
            if len(files) <= MAX_FILES: return
            files.sort(key=lambda f: f.stat().st_mtime)
            for f in files[:len(files) - MAX_FILES + MAX_FILES // 10]:
                try: os.unlink(f.path)
                except OSError: pass

    def get(self, kind, key, fetch, ttl, keep=lambda value: True):
        """新鲜就用存的；否则取新的（值得存就存下），取不到时退回存的旧结果。"""
        entry = self.read(kind, key)
        if entry and isinstance(entry.get('ts'), (int, float)) and self._wall() - entry['ts'] < ttl:
            return entry['value']
        try:
            value = fetch()
        except Exception:
            if entry: return entry['value']
            raise
        if keep(value): self.write(kind, key, value)
        return value


def lookup_cache(svc):
    """服务上的共用实例；数据目录与账本同级。"""
    cache = getattr(svc, 'lookup_cache', None)
    if cache is None:
        cache = svc.lookup_cache = LookupCache(Path(svc.store.path).parent / 'lookup-cache')
    return cache
