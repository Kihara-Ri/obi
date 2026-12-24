"""组合应用路由、OAuth 和对外入口。"""
from server.auth import oauth_api as oauth
from .http_endpoints import GET, GET_PREFIX, PUBLIC_GET, NAVIGATION_GET, TOKEN_GET, POST, UPLOAD
from server.auth.oauth_protocol import params as form_params


def authorize(h, svc, access):
    if callable(access):
        return access(h, svc)
    return not access or h.authorized()


FORM_POST = {oauth.TOKEN, oauth.REVOKE, '/oauth/device/start', '/oauth/device/poll'}
POST_LIMITS = {path: 16 * 1024 for path in (*FORM_POST, oauth.REGISTER, '/api/oauth/wanted-edit', '/api/oauth/device', '/api/oauth/consent')}


def resolve_get(path):
    if path in TOKEN_GET: return TOKEN_GET[path]
    if path in GET: return GET[path], path not in PUBLIC_GET
    for prefix, fn in GET_PREFIX.items():
        if path.startswith(prefix): return fn, True
    return None


def resolve_post(path):
    return POST.get(path)
