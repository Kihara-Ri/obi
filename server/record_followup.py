"""专辑保存后的后续处理：找新购买渠道的图标、预取新艺人资料。网页、应用和 MCP 共用，结果才一致。

都在账本提交之后执行，失败不影响已写入的内容。
"""
from contextlib import closing

from .shop_brands import normalize


def prewarm(svc):
    """账本写入后台预取新艺人：同步扫描入队、异步取数，失败静默（不影响写请求）。"""
    if svc.artists is None: return
    try:
        svc.artists.enqueue_prewarm()
    except Exception:
        pass


def known_shops(svc):
    """提交前已记过的购买渠道；只有新渠道才去找图标。"""
    with closing(svc.store.connect()) as db, db:
        return {normalize(r.get('location', '')) for r in svc.store.rows(db, 'records')}


def find_shops(svc, items, known):
    # The model can only suggest a favicon; it never overwrites the entered location.
    names = {str(item.get('location', '')).strip() for item in items if isinstance(item, dict)} - {''}
    if svc.shops:
        for name in names:
            if normalize(name) not in known:
                try: svc.shops.schedule(name)
                except Exception: pass  # Icon discovery is best-effort, never part of the ledger transaction.
