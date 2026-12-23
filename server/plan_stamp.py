"""账本计划的核对依据：按内容算，不看数据库文件有没有动过。

后台任务会自行写库（找店铺图标、自动确认艺人），上架定价和默认运费也只是备忘。它们不改账目，不能让正在确认的计划作废（I-023）。
确认艺人的计划另由 bind_artist_identity 核对当前绑定。操作记录不参与：有意义的改动必然同时改到账目。
"""
from contextlib import closing
import hashlib

IGNORED = ('shop-brand-cache-v1', 'artist-identities-v1', 'listing-plans-v1')


def ledger_stamp(store):
    digest = hashlib.sha256()
    with closing(store.connect()) as db, db:
        db.execute('BEGIN')   # 四张表取自同一时刻
        for table in ('records', 'sales', 'shipments'):
            for row in db.execute(f'SELECT id, data FROM {table} ORDER BY id'):
                digest.update(repr((table, *row)).encode())
        marks = ','.join('?' * len(IGNORED))
        for row in db.execute(f'SELECT key, data FROM meta WHERE key NOT IN ({marks}) ORDER BY key', IGNORED):
            digest.update(repr(('meta', *row)).encode())
    return digest.hexdigest()
