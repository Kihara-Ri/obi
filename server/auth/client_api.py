"""网页端管理对外调用方令牌（D-052）：设置 · 高级 · MCP 服务。

与命令行 server.client_admin 读写同一份 credentials/clients.json（agent_clients 的同一组函数）。
只在服务器版、且已绑定动态码时可用（本机模式没有调用方清单；无登录配置时这里拒绝签发）。
令牌只在签发和轮换的响应里出现一次；列表只返回名称、权限和签发时间。
"""
from pathlib import Path
import time

from domain import ValidationError
from . import agent_clients as ac
from .connection_list import annotate
from server.mcp.mcp_activity import last
from .oauth_protocol import LEVELS, permissions
from .oauth_grants import change_scopes, revoke_many
from .oauth_resources import origin, available_resources


def _root(svc):
    registry = getattr(svc, 'agent_clients', None)
    if not registry:
        return None, '本机模式不提供 MCP 服务，请使用服务器版'
    if not svc.auth or not svc.auth.configured():
        return None, '先在服务器绑定 Google Authenticator，才能签发令牌'
    return Path(registry.path).parents[1], None


def _root_or_fail(svc):
    root, reason = _root(svc)
    if not root:
        raise ValidationError(reason)
    return root


def _owner_cookie(h):
    # 入口已验证网页登录或原生 app:ledger。后者没有浏览器 Cookie。
    return None if getattr(h, 'app_actor', None) else h.headers.get('Cookie', '')


def _grant_origin(h, svc):
    base = origin(h, svc)
    if not base:
        raise ValidationError('请核对连接')
    if getattr(h, 'app_actor', None) is None and h.headers.get('Origin') != base:
        raise ValidationError('请从 Obi 设置操作')
    return base


def _grant_change(h, svc, body, *, revoke=False):
    grant = body.get('grantId')
    if not isinstance(grant, str) or 'name' in body:
        raise ValidationError('请核对连接')
    base = _grant_origin(h, svc)
    cookie = _owner_cookie(h)
    if revoke:
        svc.oauth.grants(available_resources(svc, base), cookie, revoke=grant)
        return
    scopes = ac.clean_scopes(_scopes(body))
    change_scopes(svc.oauth, cookie, base, grant, body.get('previous'), scopes)


def _revoke_many(h, svc, root, keys):
    """一次撤销多个连接。已经不在的跳过，重试同一批不会报错。"""
    if not isinstance(keys, list) or not 1 <= len(keys) <= 100 or any(not isinstance(k, str) for k in keys):
        raise ValidationError('请选择要撤销的连接')
    split = [k.partition(':') for k in keys]
    if any(kind not in ('grant', 'client') or not ident for kind, _, ident in split):
        raise ValidationError('请核对连接')
    grants = [ident for kind, _, ident in split if kind == 'grant']
    names = {ident for kind, _, ident in split if kind == 'client'}
    if grants:
        base = _grant_origin(h, svc)
        revoke_many(svc.oauth, _owner_cookie(h), available_resources(svc, base), grants)
    if names:
        with ac.edit_lock(root):
            data = ac.read(root)
            data['clients'] = [c for c in data['clients'] if c['name'] not in names]
            ac.write(root, data)


def manual_clients(root, store=None):
    clients = [{**{k: c.get(k) for k in ('name', 'scopes', 'createdAt', 'mcpOnly')}, 'lastUsed': last('client:' + c['name'], store)}
               for c in ac.read(root)['clients']]
    return clients


def _listing(h, svc, root):
    base = origin(h, svc)
    grants = svc.oauth.grants(available_resources(svc, base), _owner_cookie(h)) if base else []
    clients = manual_clients(root, svc.oauth)
    annotate(grants, clients, svc.oauth.clock() if svc.oauth else time.time())
    return {'available': True, 'path': '/mcp', 'scopes': list(ac.SCOPES), 'clients': clients,
            'grants': grants, 'bundles': LEVELS, 'permissions': permissions(ac.SCOPES)}


def _name(body):
    name = body.get('name')
    if not isinstance(name, str):
        raise ValidationError('缺少调用方名称')
    return name


def _scopes(body):
    scopes = body.get('scopes')
    if not isinstance(scopes, list) or not all(isinstance(s, str) for s in scopes):
        raise ValidationError('权限需为列表')
    return scopes


def api_clients(h, svc):
    root, reason = _root(svc)
    h.send(_listing(h, svc, root) if root else {'available': False, 'reason': reason})


def api_client_issue(h, svc, body):
    root = _root_or_fail(svc)
    token = ac.issue(root, _name(body), _scopes(body), mcp_only=True)
    h.send({'token': token, 'name': ac.clean_name(body['name']), **_listing(h, svc, root)})


def api_client_rotate(h, svc, body):
    root = _root_or_fail(svc)
    token = ac.rotate(root, _name(body))
    h.send({'token': token, 'name': body['name'], **_listing(h, svc, root)})


def api_client_scopes(h, svc, body):
    root = _root_or_fail(svc)
    if 'grantId' in body:
        _grant_change(h, svc, body)
    else:
        ac.set_scopes(root, _name(body), _scopes(body))
    h.send(_listing(h, svc, root))


def api_client_revoke(h, svc, body):
    root = _root_or_fail(svc)
    if 'connections' in body:
        _revoke_many(h, svc, root, body['connections'])
    elif 'grantId' in body:
        _grant_change(h, svc, body, revoke=True)
    else:
        ac.revoke(root, _name(body))
    h.send(_listing(h, svc, root))
