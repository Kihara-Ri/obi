"""API 路由表。新增接口 = 写一个处理函数 + 在表里加一行。

GET 处理函数签名 fn(h, svc)；POST 为 fn(h, svc, body)。
h 提供 send()/query；svc 是注入的服务集合（见 context.Services）。
"""
from contextlib import closing
import datetime
import json
import base64
import mimetypes
import re
import threading
from urllib.parse import parse_qs, urlsplit

from domain import ValidationError, clean_medium, clean_release_info, clean_start_page
from photo_uploads import MAX_BYTES, stage
from security import LoginThrottled, TotpRequired
from storage import SCHEMA, metadata_update
from . import archive, export_csv
from .artists import SourceUnavailableError
from .auth_setup import SetupRejected
from .catalog_numbers import catalog_number_key, catalog_number_keys, catalog_number_text
from .client_api import api_client_issue, api_client_revoke, api_client_rotate, api_client_scopes, api_clients
from .collection_api import api_purchased_copies, authorize_collection_read
from .cd_catalog import api_cd_catalog, authorize_cd_catalog
from .domestic_inventory import PATH as DOMESTIC, api_domestic_inventory, authorize_inventory
from .insight_api import api_insight_evaluate, api_insight_profile, api_insight_release, authorize_insight
from .state_sync import send_cached_state
from .version import uptime, version
from .listing_agent import authorize_listing_agent, api_agent_package
from .local_barcode import local_barcode_candidates
from .mcp_files import PATH as MCP_PACKAGE, api_mcp_package, open_access
from .mcp_server import api_mcp, authorize_mcp
from .listing_photos import api_photo_archive
from .trading_agent import (authorize_trading_agent, api_listing_receipt, api_paid_order,
                            api_order_settlement)
from . import oauth_api as oauth
from .oauth_protocol import params as form_params

# 所有改状态的 store 调用共用一把锁，串行化并发写
WRITE_LOCK = threading.Lock()


def recover(svc):
    """A failed committed restore must finish before another request can use its files."""
    with WRITE_LOCK:
        svc.store.finish_archive_restore()


def authorize(h, svc, access):
    if callable(access):
        return access(h, svc)
    return not access or not svc.auth or h.authorized()


def query(h):
    """URL 查询串 → 首值字典。浏览器 fetch 总是百分号编码；裸 UTF-8（如 curl 直连）按原字节recover。"""
    out = {}
    for key, values in parse_qs(urlsplit(h.path).query).items():
        fixed = []
        for v in values:
            try:
                fixed.append(v.encode('latin-1').decode('utf-8'))
            except (UnicodeEncodeError, UnicodeDecodeError):
                fixed.append(v)
        out[key] = fixed[0]
    return out


# ── GET ──────────────────────────────────────────────────────────────
def api_health(h, svc):
    """存活与版本探测：部署脚本和外部监控用，免登录，只暴露运行状态不暴露数据。"""
    try:
        with closing(svc.store.connect()) as db, db:
            db.execute('SELECT 1').fetchone()
    except Exception:
        return h.send({'ok': False, 'version': version(), 'error': 'database unavailable'}, 503)
    h.send({'ok': True, 'version': version(), 'schema': SCHEMA, 'uptime': uptime()})


def api_state(h, svc):
    store = svc.store
    service = {'login': bool(svc.auth), 'version': version(),
               'backup': svc.backups.status() if svc.backups else {}}
    # 状态只由账本库、汇率缓存和服务信息决定：三者都没变就复用上一份响应（见 state_sync.StateCache）
    rate_key = store.rates.cache_key() if store.rates else None
    key = (store.fingerprint(), _dumps_key(rate_key), _dumps_key(service))
    send_cached_state(h, svc.state_cache, key, lambda: {**store.state(), 'service': service},
                      lambda state: True)


def _dumps_key(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True)


def api_shop_brands(h, svc):
    h.send({'brands': svc.shops.index() if svc.shops else {},
            'provider': svc.shops.status() if svc.shops else {'piInstalled': False}})


def api_shop_retry(h, svc, body):
    if not svc.shops: raise ValidationError('商家图标服务不可用')
    name = str(body.get('name', '')).strip()
    from .shop_brands import normalize
    with closing(svc.store.connect()) as db, db:
        known = any(normalize(r.get('location', '')) == normalize(name)
                    for r in svc.store.rows(db, 'records'))
    if not known: raise ValidationError('请先保存该购买渠道')
    h.send({'queued': svc.shops.schedule(name, retry=True)})


def api_shop_brand_icon(h, svc):
    name = urlsplit(h.path).path.split('/')[-1]
    if not svc.shops: raise ValidationError('商家图标服务不可用')
    h.send(svc.shops.icon(name), mime='image/png', cache='private, max-age=86400')


def api_rate(h, svc):
    d = query(h).get('date', '')
    quote = svc.rates.resolve(d) if svc.rates else {'rate': None, 'status': 'unavailable'}
    h.send({'date': d, **quote})


def api_prepare_rates(h, svc, body):
    days = body.get('dates')
    if not isinstance(days, list) or len(days) > 500 or any(not isinstance(d, str) for d in days):
        raise ValidationError('汇率日期列表无效')
    if not svc.rates: return h.send({'quotes': []})
    svc.rates.warm(days, max_windows=1)
    h.send({'quotes': [svc.rates.quote(d) for d in days], 'status': svc.rates.status(days)})


def financial_command(h, svc, body, kind):
    prepared = svc.store.prepare_financial(kind, body)
    with WRITE_LOCK:
        h.send(getattr(svc.store, kind)(body, prepared=prepared))


def api_photo(h, svc):
    """实物照片 /api/photo/<32位hex记录id>/<序号>；序号按文件名排序取第一个扩展名匹配。"""
    parts = urlsplit(h.path).path.split('/')
    ok = (len(parts) == 5 and len(parts[3]) == 32
          and all(c in '0123456789abcdef' for c in parts[3]) and parts[4].isdigit())
    expected = query(h).get('photoRevision')
    if expected is not None and ok:
        if not expected.isdigit(): raise ValidationError('照片版本无效')
        with WRITE_LOCK, closing(svc.store.connect()) as db:
            record = svc.store.get(db, 'records', parts[3])
            if int(expected) != record.get('photoRevision', 0): raise ValidationError('照片已变更，请重新打开')
            files = sorted((svc.store.photos_dir / parts[3]).glob(parts[4] + '.*'))
            if not files: return h.send({'error': '照片不存在'}, 404)
            raw = files[0].read_bytes()
        # 带版本号的地址内容固定（照片一换 photoRevision 就变），可长缓存：详情缩略图、灯箱大图、
        # 保存预取共用同一地址，打开大图不再整张重下（2026-11-19）
        return h.send(raw, mime=mimetypes.guess_type(files[0])[0] or 'image/jpeg', cache='private, max-age=31536000, immutable')
    folder = svc.store.photos_dir / parts[3] if ok else None
    files = sorted(folder.glob(parts[4] + '.*')) if folder and folder.exists() else []
    if not files: return h.send({'error': '照片不存在'}, 404)
    return h.send(files[0].read_bytes(), mime=mimetypes.guess_type(files[0])[0] or 'image/jpeg')


def api_cover(h, svc):
    """封面文件 /api/cover/<16位内容哈希>.<jpg|png|webp>；内容寻址 → 可 immutable 长缓存。"""
    name = urlsplit(h.path).path.split('/')[-1]
    if not re.fullmatch(r'[0-9a-f]{16}\.(jpg|png|webp)', name):
        return h.send({'error': '封面不存在'}, 404)
    path = svc.store.covers_dir / name
    if not path.is_file(): return h.send({'error': '封面不存在'}, 404)
    mime = {'jpg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp'}[name.rsplit('.', 1)[1]]
    return h.send(path.read_bytes(), mime=mime, cache='private, max-age=31536000, immutable')


def api_album_favorites(h, svc):
    h.send(svc.store.album_favorites())


def api_album_favorite(h, svc, body):
    h.send(svc.store.set_album_favorite(body))


def api_backup(h, svc):
    """完整备份包（zip：账本 + 照片 / 封面 / 实体文件），见 server/archive.py。"""
    h.send(archive.build(svc.store), mime='application/zip', filename=archive.file_name())


def api_export(h, svc):
    stamp = datetime.date.today().strftime('%Y%m%d')
    if query(h).get('scope') == 'sales':
        return h.send(export_csv.sales_csv(svc.store.state()), mime='text/csv; charset=utf-8', filename=f'sales-{stamp}.csv')
    return h.send(export_csv.albums_csv(svc.store.state()), mime='text/csv; charset=utf-8', filename=f'albums-{stamp}.csv')


# ── POST：登录与会话 ──────────────────────────────────────────────────
def api_auth_setup(h, svc, body):
    setup = svc.auth_setup
    if setup is None:
        return h.send({'error': '首次绑定已关闭'}, 404)
    origin = h.headers.get('Origin')
    if h.headers.get('Host') != setup.host or origin != setup.origin:
        return h.send({'error': '请使用配置的 HTTPS 公网地址'}, 403)
    try:
        if 'code' not in body:
            return h.send({'key': setup.key(body.get('token'))})
        setup.confirm(body.get('token'), body['code'])
    except SetupRejected as error:
        return h.send({'error': str(error)}, error.status)
    h.send({'ok': True})


def api_login(h, svc, body):
    if not svc.auth: return h.send({'ok': True})
    try:
        token = svc.auth.login(body.get('code'))
    except LoginThrottled as error:
        return h.send({'error': str(error)}, 429, headers={'Retry-After': str(error.retry_after)})
    except TotpRequired as error:
        return h.send({'error': str(error)}, 503)
    h.send({'ok': True}, headers={'Set-Cookie': h.session_cookie(token)})


def api_logout(h, svc, body):
    if svc.auth: svc.auth.logout(h.headers.get('Cookie'))
    h.send({'ok': True}, headers={'Set-Cookie': h.session_cookie('', True)})


# ── POST：封面（只读缓存，不进写锁）─────────────────────────────────
def api_covers_search(h, svc, body):
    h.send(svc.covers.search(body.get('title', ''), body.get('artist', ''), body.get('country', 'AUTO'), body.get('releaseId')))


def api_covers_fallback(h, svc, body):
    """版本自己没有封面时的退路：同一张专辑的封面 → 同名 iTunes 数字封面（covers.fallback）。"""
    h.send({'candidate': svc.covers.fallback(body.get('title', ''), body.get('artist', ''), body.get('releaseId'),
                                             clean_medium(body.get('medium')))})


def api_covers_download(h, svc, body):
    result = svc.covers.download(body.get('token'))
    # stash（服务器模式的专辑表单带）：下载后立刻按内容哈希落盘，只回 /api/cover/ 短引用，
    # 保存时不必把整张图再从手机上传一遍。本机模式不带：下载在 net 引擎、账本在 main 引擎，文件系统不共享。
    if body.get('stash') is True:
        result = {**result, 'cover': svc.store.stash_cover({'cover': result['cover']})['cover']}
    h.send(result)


# ── 艺人资料与作品目录：外网请求不持有写锁，storage 写入由服务内部短锁串行 ──
def artists(svc):
    if svc.artists is None: raise ValidationError('艺人资料服务未启动，请重启 Obi')
    return svc.artists


def prewarm(svc):
    """账本写入后台预取新艺人：同步扫描入队、异步取数，失败静默（不影响写请求）。"""
    if svc.artists is None: return
    try:
        svc.artists.enqueue_prewarm()
    except Exception:
        pass


def _unavailable(h, exc):
    h.send({'status': 'unavailable', 'error': str(exc)}, 503)


def api_artists_resolve(h, svc, body):
    try:
        h.send(artists(svc).resolve(body.get('artist', ''), body.get('searchName'),
                                    force=bool(body.get('force'))))
    except SourceUnavailableError as exc:
        _unavailable(h, exc)


def api_artists_bind(h, svc, body):
    try:
        binding = artists(svc).bind(body.get('artist', ''), body.get('artistMbid'),
                                    body.get('expectedArtistMbid'))
        h.send({'ok': True, 'binding': binding})
    except SourceUnavailableError as exc:
        _unavailable(h, exc)


def api_artists_profile(h, svc):
    q = query(h)
    try:
        h.send(artists(svc).profile(q.get('artist', ''), refresh=q.get('refresh') == '1'))
    except SourceUnavailableError as exc:
        h.send({'artist': q.get('artist', ''), 'status': 'unavailable', 'error': str(exc)}, 503)


def api_artists_catalog(h, svc):
    q = query(h)
    try:
        h.send(artists(svc).catalog(q.get('artist', ''), q.get('offset', 0),
                                    refresh=q.get('refresh') == '1', round_id=q.get('roundId')))
    except SourceUnavailableError as exc:
        h.send({'status': 'unavailable', 'error': str(exc)}, 503)


def api_artists_work_link(h, svc, body):
    try:
        link = artists(svc).work_link(body.get('artist', ''), body.get('recordId'),
                                      body.get('releaseGroupMbid'), body.get('expectedReleaseGroupMbid'),
                                      body.get('recordArtist', ''), body.get('recordTitle', ''))
        h.send({'ok': True, 'link': link})
    except SourceUnavailableError as exc:
        _unavailable(h, exc)


def api_artists_release_check(h, svc, body):
    """按副本发行版 ID 核对所属作品；只写艺人缓存，不写账本。"""
    h.send(artists(svc).check_releases(body.get('artist', '')))


def api_artists_work_unlink(h, svc, body):
    h.send({'ok': True, **artists(svc).work_unlink(body.get('recordId'),
                                                   body.get('expectedReleaseGroupMbid'))})


def api_artists_artwork(h, svc):
    """作品缩略封面：无图 404、临时失败 503；只有本地目录缓存里出现过的作品 ID 可取。"""
    try:
        result = artists(svc).artwork(urlsplit(h.path).path.split('/')[-1])
    except SourceUnavailableError as exc:
        return h.send({'error': str(exc)}, 503)
    if result is None: return h.send({'error': '暂无封面'}, 404)
    h.send(result['data'], mime=result['mime'], cache='private, max-age=2592000')


# ── POST：账本写操作（全部走 WRITE_LOCK）────────────────────────────
def api_record_metadata(h, svc, body):
    api_records(h, svc, metadata_update(body), metadata_only=True)


def api_record_correction(h, svc, body):
    saved, audit = svc.store.correct_record_metadata(body)
    h.send({**saved, 'audit': audit})


def api_records(h, svc, body, *, metadata_only=False):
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
    if not metadata_only:
        with closing(svc.store.connect()) as db, db:
            recorded = {normalize(r.get('location', '')) for r in svc.store.rows(db, 'records')}
    for item in incoming:
        if not isinstance(item, dict): continue
        if metadata_only and 'releaseInfo' not in item: continue
        if 'releaseInfo' not in item: continue  # 没带发行资料（如只改买入金额）：保存时沿用旧值，无可核对
        info = item.get('releaseInfo') or {}
        if not isinstance(info, dict): continue
        new_barcode = info.get('barcode') or ''
        new_edition = release_identity(info)
        manual = info.get('manualRelease') == '1' and not new_edition
        old_barcode = old_edition = ''
        previous_info = {}
        if item.get('id'):
            with closing(svc.store.connect()) as db, db:
                previous = svc.store.get(db, 'records', item['id'])
            previous_info = previous.get('releaseInfo') or {}
            old_barcode = previous_info.get('barcode') or ''
            old_edition = release_identity(previous_info)
        if (new_barcode, new_edition) == (old_barcode, old_edition) and previous_info.get('barcodeConfirmedByUser'):
            info.setdefault('barcodeConfirmedByUser', '1')  # 老客户端原样保存时保留核对来源
        if info.get('barcodeConfirmedByUser'):
            # The user attests to the printed barcode. NDL only authenticates the edition.
            info = clean_release_info(info)
            if (new_barcode, new_edition) != (old_barcode, old_edition) or not previous_info.get('barcodeConfirmedByUser'):
                saved = local_barcode_candidates(svc.store, info['barcode'])
                if not any(candidate['id'] == new_edition for candidate in saved):
                    releases(svc).release_details(new_edition, 'cd')
        elif previous_info.get('barcodeConfirmedByUser') and (new_barcode, new_edition) == (old_barcode, old_edition):
            raise ValidationError('如需取消用户确认，请重新选择发行版')
        elif manual:
            pass  # 两个资料库都没有收录：按用户手动录入的版本保存，不做资料库核对，也不伪造来源。
        elif (new_barcode, new_edition) != (old_barcode, old_edition):
            if new_barcode:
                verify_barcode_release(svc, new_barcode, new_edition)
            elif old_barcode and new_edition:
                # Removing an existing barcode cannot silently retain a release
                # that MusicBrainz documents as having one.
                details = releases(svc).release_details(new_edition)
                if details.get('barcode'):
                    raise ValidationError('该发行版在 MusicBrainz 中有条码，不能直接清除；请重新选择发行版')
            elif not new_edition and (old_edition or new_barcode):
                raise ValidationError('条码或发行版本已修改，请重新查询并确认发行版')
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


def releases(svc):
    if svc.releases is None: raise ValidationError('发行资料服务未启动，请重启 Obi')
    return svc.releases


def release_identity(info):
    """已绑定的资料库版本，与候选 id 同形（MusicBrainz 为裸 UUID）；与前端 core/release-source.ts 的 identityOf 一致。"""
    if info.get('musicBrainzReleaseId'): return info['musicBrainzReleaseId']
    for field, prefix in (('discogsReleaseId', 'discogs-'), ('deezerId', 'deezer-'), ('itunesId', 'itunes-'), ('ndlBibId', 'ndl-')):
        if info.get(field): return prefix + info[field]
    return ''


def api_release(h, svc):
    q = query(h)
    h.send({'releaseInfo': releases(svc).release_details(q.get('id'), clean_medium(q.get('medium'), None))})
LOOKUP_DEADLINE = 20.0   # 秒：并发检索的总时限，到点没答复的来源不再等


def lookup_sources(svc, barcode, catno, exact, deadline=LOOKUP_DEADLINE, medium='cd'):
    """同时查所有适用来源（条码：MusicBrainz / Discogs / Deezer / iTunes；编号：MusicBrainz / Discogs / NDL），总等待只取最慢的一个，
    且不超过 deadline 秒：到点仍没答复的来源记为超时、先返回已有结果；它的线程在后台跑完，结果进各来源缓存，下次直接命中。
    MusicBrainz 结果经 exact 精确过滤，其余来源本身只做精确匹配；再由 release_merge.merge 按条码 / 编号去重排序
    （日本 JAN 只影响顺序）。sources 如实列出每个来源的结果；全部来源都不可用才报错。"""
    import time
    from concurrent.futures import ThreadPoolExecutor, TimeoutError as Slow
    from .release_merge import merge
    catalog = releases(svc)
    jobs = [('musicbrainz', lambda: exact(catalog.catalog({'title': '', 'artist': '',
            'releaseInfo': {'barcode': barcode, 'catalogNumber': catno}}, medium)))] + catalog.backups(barcode, catno, medium)
    sources, found = {}, {}
    pool = ThreadPoolExecutor(max_workers=len(jobs))
    try:
        futures = [(name, pool.submit(job)) for name, job in jobs]
        until = time.monotonic() + deadline
        for name, future in futures:
            try:
                found[name] = future.result(timeout=max(0.0, until - time.monotonic()))
            except Slow:
                sources[name] = f'{int(deadline)} 秒内没有答复，已跳过'
                continue
            except ValidationError as exc:
                sources[name] = str(exc)
                continue
            sources[name] = 'found' if found[name] else 'none'
    finally:
        pool.shutdown(wait=False)   # 不等超时的来源
    candidates = merge(found, barcode)
    if not candidates and all(v not in ('none', 'found') for v in sources.values()):
        raise ValidationError('发行资料库暂时不可用，请稍后重试（' + '；'.join(sources.values()) + '）')
    return candidates, sources


def api_barcode_lookup(h, svc, body):
    """精确条码检索所选介质，auto 查全部；自动和 CD 查询也并发查 Deezer / iTunes。"""
    barcode = body.get('barcode', '')
    from twins import clean_barcode
    barcode = clean_barcode(barcode)
    if not barcode: raise ValidationError('请输入完整的条形码')
    medium = clean_medium(body.get('medium'))
    local = local_barcode_candidates(getattr(svc, 'store', None), barcode, medium)
    if local:
        return h.send({'barcode': barcode, 'candidates': local, 'sources': {'local': 'found'}})
    candidates, sources = lookup_sources(svc, barcode, '', lambda found: [c for c in found if c['identifierMatch']
        and re.sub(r'\D', '', c['releaseInfo'].get('barcode', '')).lstrip('0') == barcode.lstrip('0')],
        medium=medium)
    h.send({'barcode': barcode, 'candidates': candidates, 'sources': sources})


def verify_barcode_release(svc, barcode, release_id):
    """Check the full barcode against the exact catalog release, never by title."""
    from twins import clean_barcode, UUID
    barcode = clean_barcode(barcode)
    if not barcode: raise ValidationError('请输入完整的条形码')
    if isinstance(release_id, str) and release_id.startswith('ndl-'):
        # 国会图书馆不登记条码：无从核对，不能凭编号条目放行一个条码
        raise ValidationError('国会图书馆（NDL）不登记条码，无法核对：请用条码重新查询选择版本，或清空条码后按编号保存')
    if isinstance(release_id, str) and release_id.startswith('itunes-'):
        # iTunes 详情不回带条码：按条码重新精确检索，看这一条目在不在结果里。
        catalog = releases(svc).itunes
        if not catalog: raise ValidationError('iTunes 发行资料来源未启用')
        if not catalog.has_barcode(release_id, barcode):
            raise ValidationError('iTunes 中该条码不属于当前发行版本，请重新查询并选择正确版本')
        return {'barcode': barcode, 'releaseId': release_id, 'valid': True}
    if isinstance(release_id, str) and (release_id.startswith('discogs-') or release_id.startswith('deezer-')):
        source = 'Discogs' if release_id.startswith('discogs-') else 'Deezer'
        published = releases(svc).release_details(release_id)
        # Discogs 可能给 "4 582213 912173"；Deezer 的 UPC-A 与日本 EAN-13 只在左侧补零上不同。
        if clean_barcode(published.get('barcode', '')).lstrip('0') != barcode.lstrip('0'):
            raise ValidationError(f'{source} 中该条码不属于当前发行版本，请重新查询并选择正确版本')
        return {'barcode': barcode, 'releaseId': release_id, 'valid': True}
    if not isinstance(release_id, str) or not UUID.fullmatch(release_id):
        raise ValidationError('请先查询并选择对应的发行版本')
    published = releases(svc).release_details(release_id)
    # 12 位 UPC-A 与补零的 13 位 EAN 是同一个码
    if clean_barcode(published.get('barcode', '')).lstrip('0') != barcode.lstrip('0'):
        raise ValidationError('MusicBrainz 中该条码不属于当前发行版本，请重新查询并选择正确版本')
    return {'barcode': barcode, 'releaseId': release_id, 'valid': True}


def api_verify_barcode(h, svc, body):
    from twins import clean_barcode
    barcode, release_id = clean_barcode(body.get('barcode')), body.get('releaseId')
    if barcode and isinstance(release_id, str) and release_id.startswith('ndl-'):
        if any(c['id'] == release_id for c in local_barcode_candidates(getattr(svc, 'store', None), barcode)):
            return h.send({'barcode': barcode, 'releaseId': release_id, 'valid': True, 'barcodeConfirmedByUser': '1'})
    h.send(verify_barcode_release(svc, barcode, release_id))


def api_catalog_number_lookup(h, svc, body):
    """Catalog number search; exact label catalog-number required, not a title guess."""
    raw = body.get('catalogNumber', '')
    if not isinstance(raw, str) or not 2 <= len(raw.strip()) <= 80:
        raise ValidationError('请输入完整的唱片编号')
    number = raw.strip()
    if not re.fullmatch(r'[\w ./+\-]+', catalog_number_text(number)) or not catalog_number_key(number):
        raise ValidationError('唱片编号包含不支持的字符')
    # A release may have multiple labels; compare each independently.
    wanted = catalog_number_key(number)
    candidates, sources = lookup_sources(svc, '', number, lambda found: [item for item in found
        if wanted in catalog_number_keys(item.get('releaseInfo', {}).get('catalogNumber'))],
        medium=clean_medium(body.get('medium')))
    exact = candidates
    h.send({'catalogNumber': number, 'candidates': exact, 'sources': sources})


def api_album_search(h, svc, body):
    """查询页文字搜索：返回按专辑去重的结果（MusicBrainz release group，Discogs master 兜底）。"""
    from server.text_search import search_albums
    text = body.get('text', '')
    if not isinstance(text, str) or len(text) > 120: raise ValidationError('搜索内容不正确')
    groups, sources = search_albums(releases(svc), text)
    from server.group_covers import attach_covers
    attach_covers(svc.covers, groups)
    h.send({'text': text.strip(), 'albums': groups, 'sources': sources})


def api_album_versions(h, svc, body):
    """展开一张专辑：列出它所选介质的版本（与条码检索同形的候选）；带上专辑名 / 艺人时并入 Discogs 同一张专辑的版本。"""
    from server.text_search import group_versions
    title, artist = body.get('title', ''), body.get('artist', '')
    if not isinstance(title, str) or not isinstance(artist, str) or len(title) > 200 or len(artist) > 200: title = artist = ''
    h.send({'candidates': group_versions(releases(svc), body.get('id', ''), title.strip(), artist.strip(),
                                         clean_medium(body.get('medium')))})


def catalog_art(svc):
    return getattr(svc, 'catalog_art', None) or twins(svc).art


_FRONT_MEMO = {}   # MB 发行版 id → 响应；入库自动配封面会再取一次，不必重复下载


def api_release_front_cover(h, svc):
    """Use ONLY the front of the confirmed MB release, not title-matched unrelated editions.
    直接取 /front-1200：CAA 对没有正面图的版本返回 404，省掉先读图集列表再下图的两次串行请求。"""
    from twins import UUID, image_type
    from server.catalog_art import ArtClient, ArtNotFound
    ident = query(h).get('id', '')
    if not isinstance(ident, str) or not UUID.fullmatch(ident):
        raise ValidationError('发行版本编号不正确')
    def reply(out):
        # stash=1（服务器模式的专辑表单）：落盘后只回短引用，保存时不再上传整张图；
        # 其余调用方与本机模式（net / main 引擎文件系统不共享）仍拿 data URL
        if query(h).get('stash') and out.get('cover'):
            out = {**out, 'cover': svc.store.stash_cover({'cover': out['cover']})['cover']}
        h.send(out)
    hit = _FRONT_MEMO.get(ident)
    if hit: return reply(hit)
    art = catalog_art(svc)
    try:
        if isinstance(art, ArtClient): raw = art.front(ident)
        else:   # 插件提供的图集接口：只有「列表 + 取图」，沿用两步
            images = art.catalog(ident).get('images', [])
            front = next((item for item in images if isinstance(item, dict) and str(item.get('id', '')).isdigit()
                          and 'Front' in item.get('types', [])), None)
            if front is None: return h.send({'cover': '', 'reason': 'no-front'})
            raw = art.image(ident, str(front['id']), preview=True)
    except ArtNotFound:
        return h.send({'cover': '', 'reason': 'no-front'})
    if len(raw) > 2500000: raise ValidationError('这一发行版的封面预览过大，请手动选择封面')
    _, mime = image_type(raw)
    out = {'cover': 'data:' + mime + ';base64,' + base64.b64encode(raw).decode('ascii'),
           'coverSource': {'title': '', 'artist': ''}}
    if isinstance(art, ArtClient):
        if len(_FRONT_MEMO) > 16: _FRONT_MEMO.pop(next(iter(_FRONT_MEMO)))
        _FRONT_MEMO[ident] = out
    reply(out)


def api_engine_plugin(h, svc): h.send(svc.plugins.status())
def api_engine_install(h, svc, body): h.send(svc.plugins.install(body.get('expectedRevision')))
def api_engine_uninstall(h, svc, body): h.send(svc.plugins.uninstall(body.get('expectedRevision')))
def api_engine_asset(h, svc):
    from urllib.parse import unquote
    tail = unquote(urlsplit(h.path).path[len('/api/plugins/album-engine/assets/'):])
    version, separator, name = tail.partition('/')
    if not separator: raise ValidationError('插件资源地址无效')
    path = svc.plugins.asset(name, version=version)
    # 资源地址带插件版本、内容由清单 sha256 固定：之前一律 no-store，每次点 3D 都要重下 Three.js 与数 MB 的 GLB。
    # 现在带强 ETag，一天内直接命中浏览器缓存，过期后 304 重新校验；同版本重装内容不变，不会读到旧文件。
    digest = svc.plugins.asset_digest(name)
    etag = f'"{digest}"' if digest else None
    cache = 'private, max-age=86400'
    if etag and h.headers.get('If-None-Match') == etag: return h.not_modified(etag, cache)
    h.send(path.read_bytes(), mime=mimetypes.guess_type(path.name)[0] or 'application/octet-stream', cache=cache if etag else None, etag=etag)
def api_twin_model_asset(h, svc):
    parts = urlsplit(h.path).path.split('/')
    if len(parts) != 5: raise ValidationError('模型资源地址无效')
    path = svc.store.published_twin_model_asset(parts[3], parts[4])
    h.send(path.read_bytes(), mime=mimetypes.guess_type(parts[4])[0] or 'application/octet-stream', cache='private, max-age=31536000, immutable')


def twins(svc):
    if svc.twins is None: raise ValidationError('数字实体服务未启动，请重启 Obi')
    return svc.twins


def api_twins(h, svc): h.send(twins(svc).index())
def api_twin_accessories(h, svc, body): h.send(twins(svc).update_accessories(body))


def api_twin_disc_calibration(h, svc, body):
    if getattr(svc, 'plugins', None): svc.plugins.service()
    h.send(svc.store.set_twin_disc_calibration(body))

def api_twin_review_asset(h, svc):
    parts = urlsplit(h.path).path.split('/')
    if len(parts) != 5: raise ValidationError('发行资料预览地址无效')
    path = svc.store.review_twin_asset(parts[3], parts[4])
    h.send(path.read_bytes(), mime=mimetypes.guess_type(path.name)[0] or 'image/jpeg', cache='private, max-age=31536000, immutable')
def api_twin_source_preview(h, svc):
    parts = urlsplit(h.path).path.split('/')
    if len(parts) != 5 or not parts[4].isdigit() or len(parts[4]) > 2:
        raise ValidationError('人工选图预览地址无效')
    raw = twins(svc).guided_image(parts[3], int(parts[4]), query(h).get('source'))
    from twins import image_type
    _, mime = image_type(raw)
    h.send(raw, mime=mime, cache='private, max-age=3600')

def api_twin_asset(h, svc):
    parts = urlsplit(h.path).path.split('/')
    if len(parts) != 5: raise ValidationError('数字实体资源地址无效')
    path = svc.store.published_twin_asset(parts[3], parts[4])
    h.send(path.read_bytes(), mime=mimetypes.guess_type(path.name)[0] or 'image/jpeg', cache='private, max-age=31536000, immutable')


# ── 路由表 ───────────────────────────────────────────────────────────
GET = {
    '/api/health': api_health,
    '/api/state': api_state,
    '/api/album-favorites': api_album_favorites,
    '/api/rate': api_rate,
    '/api/shop-brands': api_shop_brands,
    '/api/backup': api_backup,
    '/api/artists/profile': api_artists_profile,
    '/api/artists/catalog': api_artists_catalog,
    '/api/export': api_export,
    '/api/release-details': api_release,
    '/api/catalog/front-cover': api_release_front_cover,
    '/api/photos/archive': api_photo_archive,
    '/api/plugins/album-engine': api_engine_plugin,
    '/api/twins': api_twins,
    '/api/clients': api_clients,
    oauth.RESOURCE_METADATA: oauth.resource_metadata,
    oauth.SERVER_METADATA: oauth.server_metadata,
    oauth.AUTHORIZE: oauth.authorize,
    '/api/oauth/consent': oauth.consent_request,
    '/api/oauth/grants': oauth.grants,
}
PUBLIC_GET = {  # 免登录（监控与部署探测）
    '/api/health',
    oauth.RESOURCE_METADATA, oauth.SERVER_METADATA, oauth.AUTHORIZE,
    '/api/oauth/consent',  # Handler checks the enrolled owner's session before exposing the request.
}
NAVIGATION_GET = {oauth.AUTHORIZE}
GET_PREFIX = {  # 带路径参数的接口
    '/api/photo/': api_photo,
    '/api/cover/': api_cover,
    '/api/shop-brand-icon/': api_shop_brand_icon,
    '/api/artists/artwork/': api_artists_artwork,
    '/api/plugins/album-engine/assets/': api_engine_asset,
    '/api/twin-model-assets/': api_twin_model_asset,
    '/api/twin-assets/': api_twin_asset,
    '/api/twin-review-assets/': api_twin_review_asset,
    '/api/twin-source-preview/': api_twin_source_preview,
}
TOKEN_GET = {
    '/api/listing/agent/package': (api_agent_package, authorize_listing_agent),
    '/api/collection/purchases': (api_purchased_copies, authorize_collection_read),
    '/api/collection/cd-albums': (api_cd_catalog, authorize_cd_catalog),
    DOMESTIC: (api_domestic_inventory, authorize_inventory),
    '/api/insight/profile': (api_insight_profile, authorize_insight),
    '/api/insight/releases': (api_insight_release, authorize_insight),
    MCP_PACKAGE: (api_mcp_package, open_access),   # 签名下载链接本身即凭据（D-051）
}
POST = {
    # path: (处理函数, 会话登录布尔值或独立鉴权函数, 需要 WRITE_LOCK)
    '/api/rates/prepare': (api_prepare_rates, True, False),
    '/api/login': (api_login, False, False),
    '/api/setup': (api_auth_setup, False, False),
    '/api/logout': (api_logout, True, False),
    '/api/listing/details': (api_listing_details, True, True),
    '/api/listing/agent/receipts': (api_listing_receipt, authorize_trading_agent, True),
    '/api/trading/agent/orders': (api_paid_order, authorize_trading_agent, True),
    '/api/trading/agent/settlements': (api_order_settlement, authorize_trading_agent, True),
    '/api/insight/evaluate': (api_insight_evaluate, authorize_insight, False),
    '/mcp': (api_mcp, authorize_mcp, False),        # MCP 入口；写入工具自己持锁（D-051）
    oauth.REGISTER: (oauth.register, False, False),
    oauth.TOKEN: (oauth.token, False, False),
    oauth.REVOKE: (oauth.revoke_token, False, False),
    '/api/oauth/consent': (oauth.consent_decision, False, False),
    '/api/oauth/grants/revoke': (oauth.revoke_grant, True, False),
    '/api/clients/issue': (api_client_issue, True, False),      # 调用方令牌：agent_clients 自带锁（D-052）
    '/api/clients/rotate': (api_client_rotate, True, False),
    '/api/clients/scopes': (api_client_scopes, True, False),
    '/api/clients/revoke': (api_client_revoke, True, False),
    '/api/catalog/barcode': (api_barcode_lookup, True, False),
    '/api/catalog/barcode/verify': (api_verify_barcode, True, False),
    '/api/catalog/number': (api_catalog_number_lookup, True, False),
    '/api/catalog/search': (api_album_search, True, False),
    '/api/catalog/versions': (api_album_versions, True, False),
    '/api/shops/retry': (api_shop_retry, True, False),
    '/api/covers/search': (api_covers_search, True, False),
    '/api/covers/download': (api_covers_download, True, False),
    '/api/covers/fallback': (api_covers_fallback, True, False),
    '/api/artists/resolve': (api_artists_resolve, True, False),
    '/api/artists/bind': (api_artists_bind, True, False),
    '/api/artists/work-link': (api_artists_work_link, True, False),
    '/api/artists/work-unlink': (api_artists_work_unlink, True, False),
    '/api/artists/release-check': (api_artists_release_check, True, False),
    '/api/records': (api_records, True, False),            # 自己在落库时持锁（发行版核对在锁外联网）
    '/api/records/metadata': (api_record_metadata, True, False),
    '/api/records/correction': (api_record_correction, True, True),
    '/api/album-favorites': (api_album_favorite, True, True),
    '/api/bulk': (api_bulk, True, True),
    '/api/sales': (api_sales, True, False),
    '/api/sale-action': (api_sale_action, True, True),
    '/api/sale-update': (api_sale_update, True, False),
    '/api/shipments': (api_shipments, True, False),
    '/api/shipment-action': (api_shipment_action, True, True),
    '/api/shipment-update': (api_shipment_update, True, False),
    '/api/restore': (api_restore, True, True),
    '/api/modules': (api_modules, True, True),
    '/api/showcase/groups': (api_showcase_groups, True, True),
    '/api/plugins/album-engine/install': (api_engine_install, True, True),
    '/api/plugins/album-engine/uninstall': (api_engine_uninstall, True, True),
    '/api/twins/accessories': (api_twin_accessories, True, True),
    '/api/twins/disc-calibration': (api_twin_disc_calibration, True, True),
}

FORM_POST = {oauth.TOKEN, oauth.REVOKE}
POST_LIMITS = {path: 16 * 1024 for path in (*FORM_POST, oauth.REGISTER, '/api/oauth/consent')}

# 上传整个文件的写接口（请求体不是 JSON）：路径 → (处理函数, 请求体上限字节)。处理函数拿到的是落盘后的临时文件路径。
# 服务器与本机模式都按这里分发（server/http.py、server/local_entry.py），都需登录并持写锁。
def api_restore_archive(h, svc, path):
    h.send(archive.restore(svc.store, path))
    prewarm(svc)


def api_stage_photo(h, svc, path):
    h.send(stage(svc.store.path.parent, path, query(h).get('token')))


UPLOAD = {
    '/api/restore-archive': (api_restore_archive, archive.MAX_UPLOAD),
    '/api/photos/stage': (api_stage_photo, MAX_BYTES),
}


def resolve_get(path):
    if path in TOKEN_GET: return TOKEN_GET[path]
    if path in GET: return GET[path], path not in PUBLIC_GET
    for prefix, fn in GET_PREFIX.items():
        if path.startswith(prefix): return fn, True
    return None


def resolve_post(path):
    return POST.get(path)
