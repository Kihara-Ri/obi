"""派生账本的持久同步游标。索引可丢弃，业务数据始终取自同一份状态快照。"""
import json
import re
import sqlite3
from contextlib import closing
from time import time
from uuid import uuid4

from .state_sync import TABLES as STATE_TABLES

TABLES = tuple(table for table in STATE_TABLES if table != 'audit')
TOMBSTONE_SECONDS = 90 * 24 * 60 * 60

_ROWS = '''CREATE TABLE IF NOT EXISTS rows (
    tbl TEXT NOT NULL, id TEXT NOT NULL, digest BLOB NOT NULL,
    version INTEGER NOT NULL, dropped INTEGER NOT NULL, dropped_at REAL,
    PRIMARY KEY (tbl, id)
)'''
_SET_INFO = 'INSERT INTO info VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value=excluded.value'


class SyncFeed:
    def __init__(self, path):
        self.path = path

    def changes(self, cursor, prepare):
        with closing(sqlite3.connect(self.path, timeout=10)) as db, db:
            # 先串行化再取状态，防止较早的快照在并发请求中反过来推进游标。
            db.execute('BEGIN IMMEDIATE')
            db.execute('CREATE TABLE IF NOT EXISTS info (key TEXT PRIMARY KEY, value TEXT NOT NULL)')
            db.execute(_ROWS)
            db.execute('CREATE TABLE IF NOT EXISTS cursors (version INTEGER PRIMARY KEY, token TEXT NOT NULL)')
            info = dict(db.execute('SELECT key, value FROM info'))
            if not info:
                info = {'epoch': uuid4().hex, 'version': '0', 'floor': '0'}
                db.executemany(_SET_INFO, info.items())
            state, _, _, index = prepare()
            version = int(info['version']) + 1
            now = time()
            advanced = [_advance_table(db, info, table, index[table], version, now) for table in TABLES]
            if any(advanced):
                _set_info(db, info, 'version', version)
            _prune(db, info, now - TOMBSTONE_SECONDS)
            return _response(db, info, state, cursor)


def _set_info(db, info, key, value):
    info[key] = str(value)
    db.execute(_SET_INFO, (key, info[key]))


def _advance_table(db, info, table, indexed, version, now):
    before = dict(db.execute('SELECT id, digest FROM rows WHERE tbl=? AND dropped=0', (table,)))
    after = dict(indexed)
    changed = {ident: digest for ident, digest in after.items() if before.get(ident) != digest}
    db.executemany('''INSERT INTO rows VALUES (?, ?, ?, ?, 0, NULL)
        ON CONFLICT(tbl, id) DO UPDATE SET digest=excluded.digest, version=excluded.version,
        dropped=0, dropped_at=NULL''',
        ((table, ident, digest, version) for ident, digest in changed.items()))
    dropped = before.keys() - after.keys()
    db.executemany('UPDATE rows SET version=?, dropped=1, dropped_at=? WHERE tbl=? AND id=?',
                   ((version, now, table, ident) for ident in dropped))

    key = f'order:{table}'
    previous = json.loads(info[key]) if key in info else []
    current = list(after)
    if previous != current:
        _set_info(db, info, key, json.dumps(current, ensure_ascii=False))
        # 变动行会随 put 重放；只有仍保持原摘要的行彼此换位，才需要记录顺序变化。
        stable = after.keys() - changed.keys()
        if [ident for ident in previous if ident in stable] != [ident for ident in current if ident in stable]:
            _set_info(db, info, f'reordered:{table}', version)
    return bool(changed or dropped or previous != current)


def _prune(db, info, cutoff):
    expired = db.execute('SELECT MAX(version) FROM rows WHERE dropped=1 AND dropped_at<?', (cutoff,)).fetchone()[0]
    if expired is not None:
        floor = max(int(info['floor']), expired)
        _set_info(db, info, 'floor', floor)
        db.execute('DELETE FROM rows WHERE dropped=1 AND dropped_at<?', (cutoff,))
        db.execute('DELETE FROM cursors WHERE version<?', (floor,))


def _token(db, version):
    row = db.execute('SELECT token FROM cursors WHERE version=?', (version,)).fetchone()
    return row[0] if row else None


def _since(db, info, cursor, version):
    epoch, _, tail = cursor.partition(':')
    value, separator, token = tail.partition(':')
    if epoch != info['epoch'] or not re.fullmatch(r'[0-9]{1,19}', value):
        return None
    since = int(value)
    if not int(info['floor']) <= since <= version:
        return None
    # 必须带版本标识：只有 epoch:version 的游标在整目录回滚后无法核对，一律整份重拉。
    if not separator or token != _token(db, since):
        return None
    return since


def _response(db, info, state, cursor):
    version = int(info['version'])
    since = _since(db, info, cursor, version)
    token = _token(db, version)
    if token is None:
        # 整目录回滚后版本号可能被重用；按版本保存随机标识才能核对客户端见过的那一版。
        token = uuid4().hex
        db.execute('INSERT INTO cursors VALUES (?, ?)', (version, token))
    put, drop, order = {}, {}, {}
    for table in TABLES:
        rows = state[table]
        if since is None:
            put[table], drop[table] = rows, []
            continue
        changed = dict(db.execute('SELECT id, dropped FROM rows WHERE tbl=? AND version>?', (table, since)))
        put[table] = [row for row in rows if row['id'] in changed]
        drop[table] = sorted(ident for ident, dropped in changed.items() if dropped)
        # 旧行保留相对顺序，put 追加。若历史曾换位，当前索引已无法重建旧行序，附完整顺序。
        ids = [row['id'] for row in rows]
        rebuilt = [ident for ident in ids if ident not in changed] + [row['id'] for row in put[table]]
        if rebuilt != ids or since < int(info.get(f'reordered:{table}', '0')):
            order[table] = ids
    out = {'epoch': info['epoch'], 'version': version, 'put': put, 'drop': drop, 'reset': since is None}
    out['cursor'] = f"{info['epoch']}:{version}:{token}"
    if order:
        out['order'] = order
    for key in ('settings', 'modules', 'audit', 'rateService', 'service'):
        if key in state:
            out[key] = state[key]
    return out
