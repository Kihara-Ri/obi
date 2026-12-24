"""对外令牌鉴权：调用方清单 credentials/clients.json（按权限，D-050）。

旧的单功能令牌文件在启动时并入清单（legacy_tokens），这里只认清单。
"""
from .agent_clients import SCOPES


def missing_scope(required, scopes):
    """单项用字符串，全部需要用元组，满足其一用列表。返回首个缺失权限。"""
    if isinstance(required, str):
        return None if required in scopes else required
    if isinstance(required, list):
        return None if any(s in scopes for s in required) else required[0]
    return next((s for s in required if s not in scopes), None)


def authorize_scope(h, svc, scope, label):
    """404 未开通 → 401 令牌无效 → 403 调用方缺少此权限。"""
    h.source = 'API'
    registry = getattr(svc, 'agent_clients', None)
    if not (registry and registry.grants(scope)):
        h.send({'error': f'{label} 接口未启用'}, 404)
        return False
    scheme, _, token = h.headers.get('Authorization', '').partition(' ')
    if scheme.lower() == 'bearer' and token:
        client = registry.credential(token)
        if client:
            h.actor, h.connection = client[0], 'client:' + client[0]
            if client[2]:
                h.send({'error': '此令牌仅限 MCP 使用'}, 403)
                return False
            if not missing_scope(scope, client[1]):
                return True
            h.send({'error': f'调用方「{client[0]}」没有 {scope} 权限'}, 403)
            return False
    h.send({'error': f'需要有效的{label}令牌'}, 401, headers={'WWW-Authenticate': 'Bearer'})
    return False


def scope_guard(scope, label):
    def authorize(h, svc):
        return authorize_scope(h, svc, scope, label)
    authorize.__name__ = 'authorize_' + scope.replace(':', '_')
    return authorize


def caller(svc, token):
    """令牌 → (调用方名称, 权限集合)；MCP 一个入口承载多项权限时用。未知令牌返回 None。"""
    registry = getattr(svc, 'agent_clients', None)
    return registry.lookup(token) if registry and token else None


def any_enabled(svc):
    registry = getattr(svc, 'agent_clients', None)
    return bool(registry and any(registry.grants(scope) for scope in SCOPES))


def full_access(scopes):
    """「完整管理」：持有全部 MCP 业务权限。写入免逐次允许（D-070）；少任何一项都不算。"""
    from .client_scope_storage import SCOPES
    return set(SCOPES) <= set(scopes)
