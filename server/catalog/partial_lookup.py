"""发行版检索的单库重试：记住最近几次查询里各资料库已经拿到的结果，重试时只重查指定的那个库。

只存在进程内、10 分钟内有效；过期、重启或没记录时照常全部重查。"""
import copy
import threading
import time

TTL = 600.0
LIMIT = 32
_lock = threading.Lock()


def recall(svc, key):
    """返回 (各库结果, 各库状态)；没有可用记录返回 None。"""
    with _lock:
        entry = getattr(svc, '_partial_lookups', {}).get(key)
        if not entry or time.monotonic() - entry[0] > TTL:
            return None
        return copy.deepcopy(entry[1]), dict(entry[2])


def remember(svc, key, found, sources):
    """全部成功时不用记；有库失败才留下成功的那些。"""
    with _lock:
        store = getattr(svc, '_partial_lookups', None)
        if store is None:
            store = svc._partial_lookups = {}
        store.pop(key, None)
        if all(state in ('found', 'none') for state in sources.values()):
            return
        store[key] = (time.monotonic(), copy.deepcopy(found), dict(sources))
        while len(store) > LIMIT:
            store.pop(next(iter(store)))
