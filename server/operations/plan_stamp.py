"""账本计划的核对依据：按内容算，不看数据库文件有没有动过。

后台任务会自行写库（找店铺图标、自动确认艺人），上架定价和默认运费也只是备忘。它们不改账目，不能让正在确认的计划作废（I-023）。
确认艺人的计划另由 bind_artist_identity 核对当前绑定。操作记录不参与：有意义的改动必然同时改到账目。
"""
import hashlib

IGNORED = ('shop-brand-cache-v1', 'artist-identities-v1', 'listing-plans-v1')


def ledger_stamp(store):
    digest = hashlib.sha256()
    with store.snapshot() as db:
        for row in store.plan_rows(db, IGNORED):
            digest.update(repr(row).encode())
    return digest.hexdigest()
