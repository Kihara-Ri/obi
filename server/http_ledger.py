"""账本写入、资料修订、交易、运输与导入。"""
from . import archive, cover_store
from .http_params import query
from .record_release import prepare_release_update
from .write_control import WRITE_LOCK
from contextlib import closing
from domain import clean_start_page
from photo_uploads import stage
from storage import metadata_update


def financial_command(h, svc, body, kind):
    prepared = svc.store.prepare_financial(kind, body)
    with WRITE_LOCK:
        h.send(getattr(svc.store, kind)(body, prepared=prepared))


def prewarm(svc):
    """账本写入后台预取新艺人：同步扫描入队、异步取数，失败静默（不影响写请求）。"""
    if svc.artists is None: return
    try:
        svc.artists.enqueue_prewarm()
    except Exception:
        pass


def api_record_metadata(h, svc, body):
    api_records(h, svc, metadata_update(body), metadata_only=True)


def api_record_correction(h, svc, body):
    saved, audit = svc.store.correct_record_metadata(body)
    h.send({**saved, 'audit': audit})


def api_records(h, svc, body, *, metadata_only=False):
    from .record_requirements import check_save
    # 路由表不替它加 WRITE_LOCK：发行版核对要联网，放在锁外；只有落库那一步持锁。
    # 核对用的旧资料若在此期间被改，Store.save 的 revision 复核会拒绝这次保存。
    # Discover only newly recorded purchase channels, after the ledger write commits.
    # The model can only suggest a favicon; it never overwrites the entered location.
    incoming = body.get('items') if isinstance(body, dict) and 'items' in body else [body]
    if not isinstance(incoming, list): incoming = []
    proposed = {str(item.get('location', '')).strip() for item in incoming if isinstance(item, dict)}
    proposed.discard('')
    from .shop_brands import normalize
    recorded = set()
    with closing(svc.store.connect()) as db, db:
        modules = svc.store.meta_get(db, 'modules-v1')
        if not metadata_only:
            recorded = {normalize(r.get('location', '')) for r in svc.store.rows(db, 'records')}
    for item in incoming:
        if not isinstance(item, dict): continue
        previous = None
        if item.get('id'):
            with closing(svc.store.connect()) as db, db:
                previous = svc.store.get(db, 'records', item['id'])
        info = item.get('releaseInfo')
        # 没带发行资料（如只改买入金额）：保存时沿用旧值，无可核对
        if isinstance(info, dict):
            item['releaseInfo'] = prepare_release_update(svc, info, (previous or {}).get('releaseInfo') or {})
        check_save(item, previous, modules, metadata_only=metadata_only)
    with WRITE_LOCK:
        h.send(svc.store.save(body, metadata_only=True) if metadata_only else svc.store.save(body))
    if svc.shops and not metadata_only:
        for name in proposed:
            if normalize(name) not in recorded:
                try: svc.shops.schedule(name)
                except Exception: pass  # Icon discovery is best-effort, never part of the ledger transaction.
    prewarm(svc)


def api_bulk(h, svc, body):
    h.send(svc.store.bulk(body))
    prewarm(svc)


def api_listing_details(h, svc, body): h.send(svc.store.save_listing_details(body))


def api_sales(h, svc, body): financial_command(h, svc, body, 'sell')


def api_sale_action(h, svc, body): h.send(svc.store.sale_action(body))


def api_sale_update(h, svc, body): financial_command(h, svc, body, 'update_sale')


def api_shipments(h, svc, body): financial_command(h, svc, body, 'ship')


def api_shipment_action(h, svc, body): h.send(svc.store.shipment_action(body))


def api_shipment_update(h, svc, body): financial_command(h, svc, body, 'update_shipment')


def api_restore(h, svc, body):
    h.send(svc.store.restore_backup(body))
    prewarm(svc)


def api_modules(h, svc, body):
    start_page = clean_start_page(body['startPage']) if 'startPage' in body else None
    h.send(svc.store.set_modules(body.get('enabled'), start_page))


def api_showcase_groups(h, svc, body): h.send(svc.store.change_showcase_groups(body))


def api_reservations(h, svc, body):
    from .wanted_artwork import incoming, enrich
    added = incoming(body)
    enrich(svc, added)
    with WRITE_LOCK:
        doc = svc.store.change_reservations(body)
    if added:
        cover_store.warm(svc, added)
    h.send(doc)


def api_restore_archive(h, svc, path):
    h.send(archive.restore(svc.store, path))
    prewarm(svc)


def api_stage_photo(h, svc, path):
    h.send(stage(svc.store.path.parent, path, query(h).get('token')))
