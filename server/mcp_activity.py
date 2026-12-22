"""MCP 和原生应用的最近活动时间，供设置页显示「几分钟前」并判断连接是否闲置。

最新时间放内存，另按 SAVE_EVERY 限频写进认证库的 connection_use 表，重启后仍能看到。
不为每个请求写盘，所以重启后读到的时间可能偏早，最多差 SAVE_EVERY 秒。写盘失败不影响请求本身。
单独建表而不给 oauth_grants 加列：旧版本按列数插入授权，回滚后加列会让它无法批准新连接。
键：手工令牌 'client:<名称>'，网页授权 'grant:<授权 id>'。
"""
import logging
import sqlite3
import threading
import time

SAVE_EVERY = 300
SCHEMA = 'CREATE TABLE IF NOT EXISTS connection_use (key TEXT PRIMARY KEY, at INTEGER NOT NULL);'
_SEEN = {}
_LOCK = threading.Lock()


def load(db):
    """建表、清掉已撤销授权的记录，返回已保存的时间。"""
    db.execute(SCHEMA)
    db.execute("""DELETE FROM connection_use WHERE key LIKE 'grant:%'
                  AND substr(key,7) NOT IN (SELECT id FROM oauth_grants)""")
    return {row['key']: row['at'] for row in db.execute('SELECT key,at FROM connection_use')}


def seen(key, clock=time.time, store=None):
    now = int(clock())
    with _LOCK:
        _SEEN[key] = now
        if store is None or now - store.used.get(key, -SAVE_EVERY) < SAVE_EVERY:
            return
        store.used[key] = now
    _save(store, {key: now})


def last(key, store=None):
    with _LOCK:
        times = [t for t in (_SEEN.get(key), store.used.get(key) if store else None) if t]
    return max(times) if times else None


def backfill(store, journal):
    """首次升级时没有保存过时间，从已有的操作记录补一次。"""
    if store.used:
        return
    found = journal.last_used()
    if found:
        with _LOCK:
            store.used.update(found)
        _save(store, found)


def _save(store, times):
    try:
        with store.database(write=True) as db:
            db.executemany('''INSERT INTO connection_use VALUES (?,?)
                              ON CONFLICT(key) DO UPDATE SET at=max(at,excluded.at)''', list(times.items()))
    except sqlite3.Error:
        logging.exception('连接的最近活动时间写入失败')
