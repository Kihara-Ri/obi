"""健康检查、应用状态、身份验证与备份。"""
import datetime
from . import archive, export_csv
from .auth_setup import SetupRejected
from .http_params import query
from .state_sync import cached_state, send_cached_state, send_conditional_json
from .version import API_LEVEL, uptime, version
from contextlib import closing
from domain import ValidationError
from security import LoginThrottled, TotpRequired
from storage import SCHEMA
from urllib.parse import urlsplit


def api_health(h, svc):
    """存活与版本探测：部署脚本和外部监控用，免登录，只暴露运行状态不暴露数据。"""
    try:
        with closing(svc.store.connect()) as db, db:
            db.execute('SELECT 1').fetchone()
    except Exception:
        return h.send({'ok': False, 'version': version(), 'error': 'database unavailable'}, 503)
    h.send({'ok': True, 'version': version(), 'schema': SCHEMA, 'uptime': uptime(), 'apiLevel': API_LEVEL})


def api_state(h, svc):
    send_cached_state(h, svc)


def api_sync_changes(h, svc):
    changes = svc.sync_feed.changes(query(h).get('since', ''), lambda: cached_state(svc))
    send_conditional_json(h, changes)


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


def api_album_favorites(h, svc):
    h.send(svc.store.album_favorites())


def api_album_favorite(h, svc, body):
    h.send(svc.store.set_album_favorite(body))


def api_purchase_draft_discard(h, svc, body):
    from .purchase_drafts import discard
    draft_id = body.get('id') if isinstance(body, dict) else None
    if not isinstance(draft_id, str) or not draft_id:
        raise ValidationError('缺少草稿编号')
    h.send(discard(svc.store, draft_id))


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
