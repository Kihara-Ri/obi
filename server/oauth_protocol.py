"""OAuth validation shared by registration, authorization and token endpoints."""
import base64
import binascii
import hashlib
import hmac
import re
from urllib.parse import parse_qs, unquote_plus, urlencode, urlsplit, urlunsplit

from .client_scope_storage import SCOPES
from .oauth_store import OAuthError, digest

CONNECT_SCOPE = 'mcp:connect'
CORRECTION_SCOPE = 'record:correct'
DRAFT_SCOPE = 'purchase:draft'
RESERVE_READ, RESERVE_WRITE = 'reserve:read', 'reserve:write'
AUTH_METHODS = ('none', 'client_secret_basic', 'client_secret_post')
GRANT_TYPES = ('authorization_code', 'refresh_token')
SCOPE_INFO = {
    CONNECT_SCOPE: ('建立 MCP 连接', '连接 Obi。仅有此权限时，不读取账本或执行工具。'),
    'collection:read': ('查已购唱片', '查有买入依据的唱片及副本状态，不含金额和照片。'),
    'collection:list': ('全库 CD 目录', '读全库 CD 的作品、版次识别码和副本数。'),
    'inventory:read': ('国内实物库存', '逐件读国内实物、上架标记与照片数量，不含原图。'),
    'listing:read': ('上架资料', '查国内和海外库存，读取单件资料和实物原图。'),
    'insight:read': ('采购评估', '读取成本、利润和周转的统计与候选评估。'),
    'trading:write': ('交易入账', '可登记上架、付款、确认收货和到账，改变账本；可列出还没到账的闲鱼订单。'),
    DRAFT_SCOPE: ('记待确认买入', '把决定买的唱片写成「待确认买入」草稿，由你在 Obi 里核对后入账或丢弃；不直接改账本。'),
    RESERVE_READ: ('查委托', '读「我自己想要的」和客户委托里的专辑、状态和客户称呼，不含定金与交付。'),
    RESERVE_WRITE: ('改委托', '在你点选的委托里加专辑、标记已找到或撤回待找；弹出选项卡片让你选。定金、交付和删除客户仍在 Obi 里操作。'),
    CORRECTION_SCOPE: ('更正副本标题和版号', '可查副本当前的专辑名、唱片编号和版本，并修改指定副本的这两项。发行版匹配、照片、库存和交易保持原样。'),
}
OAUTH_SCOPES = (CONNECT_SCOPE, *SCOPES)
WRITE_SCOPES = ('trading:write', CORRECTION_SCOPE, DRAFT_SCOPE, RESERVE_WRITE)
# 按场景打包（审批页、签发表单）：底下仍是细分权限，场景只是常用组合
BUNDLES = (
    ('inventory', '盘点', ('inventory:read', 'collection:list')),
    ('purchasing', '采购', ('insight:read', 'collection:read', DRAFT_SCOPE)),
    ('selling', '上架卖货', ('listing:read', 'trading:write')),
    ('correcting', '校对资料', (CORRECTION_SCOPE,)),
    ('finding', '找唱片', (RESERVE_READ, RESERVE_WRITE, 'insight:read', DRAFT_SCOPE)),
)


def bundles_of(scopes):
    """申请里完整包含的场景。"""
    held = set(scopes)
    return [{'id': key, 'label': label, 'scopes': list(members)} for key, label, members in BUNDLES if held >= set(members)]
VERIFIER = re.compile(r'[A-Za-z0-9._~-]{43,128}')
CHALLENGE = re.compile(r'[A-Za-z0-9_-]{43}')
HANDLE = re.compile(r'[A-Za-z0-9_-]{43}')
LOOPBACK = ('127.0.0.1', '::1', 'localhost')


def params(query):
    values = parse_qs(query, keep_blank_values=True, max_num_fields=30, errors='strict')
    if any(len(v) != 1 for v in values.values()):
        raise OAuthError('invalid_request', '参数不能重复')
    return {k: v[0] for k, v in values.items()}


def _choice_list(value, choices):
    return isinstance(value, list) and bool(value) and all(isinstance(v, str) and v in choices for v in value)


def redirect_uri(value):
    if not isinstance(value, str) or len(value) > 2048 or not re.fullmatch(r'[!-~]+', value) or '\\' in value or '#' in value:
        raise OAuthError('invalid_redirect_uri')
    try:
        parts = urlsplit(value)
        query = parse_qs(parts.query, keep_blank_values=True, max_num_fields=30)
        valid = (parts.hostname and parts.username is None and '%' not in parts.netloc
                 and re.fullmatch(r'[a-zA-Z0-9.:-]+', parts.hostname)
                 and (parts.port is None or parts.port > 0)
                 and (parts.scheme == 'https' or (parts.scheme == 'http' and parts.hostname in LOOPBACK))
                 and not (query.keys() & {'code', 'state', 'iss', 'error', 'error_description', 'error_uri'}))
    except ValueError:
        valid = False
    if not valid:
        raise OAuthError('invalid_redirect_uri')
    return parts


def matches_redirect(value, meta):
    parts = redirect_uri(value)
    for registered in meta['redirect_uris']:
        if registered == value:
            return True
        if parts.scheme == 'http' and meta['application_type'] == 'native':
            known = redirect_uri(registered)
            if known._replace(netloc=known.hostname) == parts._replace(netloc=parts.hostname):
                return True
    return False


def registration(body):
    uris = body.get('redirect_uris')
    if not isinstance(uris, list) or not 1 <= len(uris) <= 8:
        raise OAuthError('invalid_redirect_uri')
    redirects = [redirect_uri(uri) for uri in uris]
    application = body.get('application_type', 'native' if all(p.scheme == 'http' for p in redirects) else 'web')
    method = body.get('token_endpoint_auth_method', 'client_secret_basic')
    grants = body.get('grant_types', ['authorization_code'])
    response = body.get('response_types', ['code'])
    name, purpose = body.get('client_name', ''), body.get('client_purpose', '')
    if (application not in ('web', 'native') or method not in AUTH_METHODS or response != ['code']
            or not _choice_list(grants, GRANT_TYPES) or 'authorization_code' not in grants
            or (application == 'web' and any(p.scheme == 'http' for p in redirects))
            or not isinstance(name, str) or len(name) > 120 or not isinstance(purpose, str) or len(purpose) > 240):
        raise OAuthError('invalid_client_metadata')
    # Ignore display-control characters and keep branding clearly separate from the redirect identity.
    clean = lambda value: ''.join(c for c in value if c.isprintable()).strip()
    return {'redirect_uris': list(dict.fromkeys(uris)), 'application_type': application,
            'token_endpoint_auth_method': method, 'grant_types': list(dict.fromkeys(grants)),
            'response_types': response, 'client_name': clean(name), 'client_purpose': clean(purpose)}


def scopes(value):
    if not value or any(scope not in OAUTH_SCOPES for scope in value.split(' ')):
        raise OAuthError('invalid_scope')
    return ' '.join(dict.fromkeys(value.split(' ')))


def resource_check(value, expected):
    if value != expected:
        raise OAuthError('invalid_target')


def auth_request(query, resource):
    if query.get('response_type') != 'code':
        raise OAuthError('unsupported_response_type')
    challenge = query.get('code_challenge', '')
    if query.get('code_challenge_method') != 'S256' or not CHALLENGE.fullmatch(challenge):
        raise OAuthError('invalid_request', '需要 S256 PKCE')
    resource_check(query.get('resource'), resource)
    return {'client_id': query['client_id'], 'redirect_uri': query['redirect_uri'], 'challenge': challenge,
            'resource': resource, 'scope': scopes(query.get('scope', CONNECT_SCOPE)), 'state': query.get('state')}


def response_uri(uri, issuer, state, **response):
    parts = redirect_uri(uri)
    params = {'iss': issuer, **response}
    if state is not None:
        params['state'] = state
    query = (parts.query + '&' if parts.query else '') + urlencode(params)
    return urlunsplit(parts._replace(query=query))


def code_challenge(verifier):
    if not VERIFIER.fullmatch(verifier or ''):
        raise OAuthError('invalid_grant')
    return base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b'=').decode()


def authenticate(store, issuer, body, auth):
    client_id, secret = body.get('client_id', ''), body.get('client_secret', '')
    method = 'client_secret_post' if 'client_secret' in body else 'none'
    if auth:
        try:
            scheme, _, opaque = auth.partition(' ')
            if scheme.lower() != 'basic' or method != 'none':
                raise ValueError
            client, separator, password = base64.b64decode(opaque, validate=True).decode('ascii').partition(':')
            if not separator or (client_id and client_id != unquote_plus(client)):
                raise ValueError
            client_id, secret, method = unquote_plus(client), unquote_plus(password), 'client_secret_basic'
        except (ValueError, binascii.Error):
            raise OAuthError('invalid_client', status=401) from None
    meta, saved = store.client(issuer, client_id)
    if not meta or method != meta['token_endpoint_auth_method'] or (saved and not hmac.compare_digest(saved, digest(secret))):
        raise OAuthError('invalid_client', status=401)
    return client_id, meta
