"""MCP 与原生应用共用的 OAuth 发现、审批和令牌接口。"""
import hmac
from urllib.parse import urlsplit

from . import oauth_protocol as protocol, oauth_tokens
from .oauth_resources import (APP_METADATA, APP_RESOURCE, RESOURCE, RESOURCE_METADATA,
                              available_resources, challenge, origin, ready, requested_resource)
from .oauth_store import ACCESS_TTL, OAuthError

AUTHORIZE = '/oauth/authorize'
CONSENT = '/oauth/consent'
TOKEN = '/oauth/token'
REGISTER = '/oauth/register'
REVOKE = '/oauth/revoke'
SERVER_METADATA = '/.well-known/oauth-authorization-server'
NO_REFERRER = {'Referrer-Policy': 'no-referrer'}


def _error(h, exc):
    data = {'error': exc.code}
    if str(exc):
        data['error_description'] = str(exc)
    headers = {**NO_REFERRER, 'Pragma': 'no-cache'}
    if exc.code == 'invalid_client' and h.headers.get('Authorization', '').lower().startswith('basic '):
        headers['WWW-Authenticate'] = 'Basic realm="Obi OAuth"'
    h.send(data, exc.status, headers=headers)


def _endpoint(fn):
    def handler(h, svc, *args):
        root = ready(h, svc)
        if not root:
            return h.send({'error': 'OAuth 授权不可用'}, 404)
        try:
            return fn(h, svc, root, *args)
        except OAuthError as exc:
            return _error(h, exc)
        except (ValueError, KeyError):
            return _error(h, OAuthError('invalid_request'))
    return handler


def _query(h):
    query = urlsplit(h.path).query
    if len(query) > 8192:
        raise OAuthError('invalid_request')
    return protocol.params(query)


def _navigate(h, location):
    h.send(b'', 303, headers={**NO_REFERRER, 'Location': location})


@_endpoint
def resource_metadata(h, svc, root):
    h.send({'resource': root + RESOURCE, 'authorization_servers': [root],
            'bearer_methods_supported': ['header'], 'scopes_supported': [protocol.CONNECT_SCOPE]})


@_endpoint
def app_metadata(h, svc, root):
    resource = root + APP_RESOURCE
    if resource not in available_resources(svc, root):
        return h.send({'error': 'OAuth 授权不可用'}, 404)
    h.send({'resource': resource, 'authorization_servers': [root],
            'bearer_methods_supported': ['header'], 'scopes_supported': [protocol.APP_SCOPE]})


@_endpoint
def server_metadata(h, svc, root):
    scopes = list(protocol.MCP_SCOPES)
    if root + APP_RESOURCE in available_resources(svc, root):
        scopes.append(protocol.APP_SCOPE)
    h.send({'issuer': root, 'authorization_endpoint': root + AUTHORIZE, 'token_endpoint': root + TOKEN,
            'registration_endpoint': root + REGISTER, 'revocation_endpoint': root + REVOKE,
            'scopes_supported': scopes, 'response_types_supported': ['code'],
            'grant_types_supported': list(protocol.GRANT_TYPES), 'token_endpoint_auth_methods_supported': list(protocol.AUTH_METHODS),
            'revocation_endpoint_auth_methods_supported': list(protocol.AUTH_METHODS),
            'code_challenge_methods_supported': ['S256'], 'authorization_response_iss_parameter_supported': True})


@_endpoint
def register(h, svc, root, body):
    h.send(svc.oauth.register(root, protocol.registration(body)), 201, headers={'Pragma': 'no-cache'})


@_endpoint
def authorize(h, svc, root):
    params = _query(h)
    client, _ = svc.oauth.client(root, params.get('client_id', ''))
    uri = params.get('redirect_uri', '')
    if not client or not protocol.matches_redirect(uri, client):
        raise OAuthError('invalid_request', '客户端或登记回调地址不匹配')
    try:
        resource = requested_resource(svc, root, params)
        request = protocol.auth_request(params, resource, app=resource == root + APP_RESOURCE)
    except OAuthError as exc:
        return _navigate(h, protocol.response_uri(uri, root, params.get('state'), error=exc.code))
    request['renewable'] = 'refresh_token' in client['grant_types']
    pending = svc.oauth.begin(request)
    _navigate(h, CONSENT + '#request=' + pending)


def _session(h, svc, pending):
    if not isinstance(pending, str) or not protocol.HANDLE.fullmatch(pending):
        raise OAuthError('invalid_request', '申请编号无效')
    cookie = h.headers.get('Cookie', '')
    token = svc.auth.token(cookie)
    csrf = hmac.digest(token.encode(), ('obi-oauth-consent:' + pending).encode(), 'sha256').hex()
    return cookie, csrf


@_endpoint
def consent_request(h, svc, root):
    pending = _query(h).get('request')
    cookie, csrf = _session(h, svc, pending)
    with svc.oauth.database() as db:
        _, request = svc.oauth.pending(db, pending, available_resources(svc, root), cookie)
    meta, _ = svc.oauth.client(root, request['client_id'])
    h.send({'clientId': request['client_id'], 'redirectUri': request['redirect_uri'],
            'name': meta['client_name'], 'purpose': meta['client_purpose'], 'csrf': csrf,
            'onceSeconds': ACCESS_TTL,
            'groups': [{'id': key, 'label': label, 'write': any(s in protocol.WRITE_SCOPES for s in items),
                        'effects': [protocol.SCOPE_INFO[s][1] for s in items]}
                       for key, (label, items) in protocol.CONNECT_GROUPS.items()]
                      if request['resource'] == root + RESOURCE and request['scope'] == protocol.CONNECT_SCOPE else [],
            'renewable': request['renewable'],
            # iOS 应用每次打开都要同步：可续期时预选「允许至撤销」，MCP 客户端仍默认仅本次
            'suggestRemember': request['renewable'] and request['resource'] == root + APP_RESOURCE,
            'bundles': [b['label'] for b in protocol.bundles_of(request['scope'].split())],
            'scopes': [{'id': item, 'label': protocol.SCOPE_INFO[item][0], 'effect': protocol.SCOPE_INFO[item][1],
                        'write': item in protocol.WRITE_SCOPES} for item in request['scope'].split()]}, headers=NO_REFERRER)


def _same_origin(h, root):
    if h.headers.get('Origin') != root:
        raise OAuthError('access_denied', '需要从 Obi 网页操作', 403)


def _decision(h, svc, root, body):
    _same_origin(h, root)
    cookie, csrf = _session(h, svc, body.get('request'))
    submitted, choice = body.get('csrf'), body.get('decision')
    if not isinstance(submitted, str) or not submitted.isascii() or not hmac.compare_digest(submitted, csrf):
        raise OAuthError('access_denied', '请重新打开审批页', 403)
    if choice not in ('deny', 'once', 'remember'):
        raise OAuthError('invalid_request')
    return cookie, choice


@_endpoint
def consent_decision(h, svc, root, body):
    cookie, choice = _decision(h, svc, root, body)
    request, code = svc.oauth.decide(body['request'], available_resources(svc, root), cookie, choice, body.get("groups", []))
    response = {'code': code} if code else {'error': 'access_denied'}
    h.send({'redirect': protocol.response_uri(request['redirect_uri'], root, request['state'], **response)}, headers=NO_REFERRER)


@_endpoint
def grants(h, svc, root):
    h.send({'grants': svc.oauth.grants(available_resources(svc, root), h.headers.get('Cookie', ''))})


@_endpoint
def revoke_grant(h, svc, root, body):
    _same_origin(h, root)
    if not isinstance(body.get('id'), str):
        raise OAuthError('invalid_request')
    h.send({'grants': svc.oauth.grants(available_resources(svc, root), h.headers.get('Cookie', ''), revoke=body['id'])})


@_endpoint
def token(h, svc, root, body):
    store = svc.oauth
    cid, meta = protocol.authenticate(store, root, body, h.headers.get('Authorization', ''))
    flow = body.get('grant_type')
    if flow not in protocol.GRANT_TYPES:
        raise OAuthError('unsupported_grant_type')
    if flow not in meta['grant_types']:
        raise OAuthError('unauthorized_client')
    resource = requested_resource(svc, root, body)
    if flow == 'authorization_code':
        result = oauth_tokens.exchange(store, cid, resource, body['code'], body.get('redirect_uri'),
                                       protocol.code_challenge(body.get('code_verifier')), 'refresh_token' in meta['grant_types'])
    else:
        scope = protocol.scopes(body['scope'], app=resource == root + APP_RESOURCE) if 'scope' in body else None
        result = oauth_tokens.renew(store, cid, resource, body['refresh_token'], scope)
    h.send(result, headers={'Pragma': 'no-cache'})


@_endpoint
def revoke_token(h, svc, root, body):
    cid, _ = protocol.authenticate(svc.oauth, root, body, h.headers.get('Authorization', ''))
    oauth_tokens.revoke(svc.oauth, cid, available_resources(svc, root), body['token'])
    h.send(b'', 200, headers={'Pragma': 'no-cache'})
