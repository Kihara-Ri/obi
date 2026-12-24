"""Obi device profile, restricted to the configured HTTPS issuer."""
from . import oauth_device as device, oauth_protocol as protocol
from .oauth_api import NO_REFERRER, _decision, _endpoint, _same_origin, _session
from .oauth_store import ACCESS_TTL, OAuthError


def _public(svc, root):
    if root != svc.public_origin or not root.startswith('https://'):
        raise OAuthError('invalid_target')


@_endpoint
def start(h, svc, root, body):
    _public(svc, root)
    h.send(device.start(svc.oauth, root, body), headers=NO_REFERRER)


@_endpoint
def poll(h, svc, root, body):
    _public(svc, root)
    h.send(device.poll(svc.oauth, root, body), headers=NO_REFERRER)


@_endpoint
def consent(h, svc, root, body):
    _public(svc, root)
    _same_origin(h, root)
    handle = body.get('request')
    if 'decision' in body:
        cookie, choice = _decision(h, svc, root, body)
        device.review(svc.oauth, root, handle, cookie, choice)
        return h.send({'decision': choice}, headers=NO_REFERRER)
    cookie, csrf = _session(h, svc, handle)
    expires, scope = device.review(svc.oauth, root, handle, cookie)
    h.send(dict(clientId=device.client_id(root), name='Codex · Mac 账本适配器' if scope == device.LIBRARY else device.NAME,
                purpose='管理唱片、客户及账本' if scope == device.LIBRARY else '查询和修改委托',
                userCode=device.check_code(handle), expiresAt=expires, csrf=csrf,
                onceSeconds=ACCESS_TTL, renewable=True,
                scopes=[dict(id=s, label=protocol.SCOPE_INFO[s][0], effect=protocol.SCOPE_INFO[s][1],
                             write=s in protocol.WRITE_SCOPES) for s in scope.split()]), headers=NO_REFERRER)


@_endpoint
def edit(h, svc, root, body):
    from domain import ValidationError
    from server.reservations.wanted_edits import review
    _public(svc, root)
    _same_origin(h, root)
    handle = body.get('request')
    cookie, csrf = _session(h, svc, handle)
    if 'decision' in body:
        _decision(h, svc, root, body)
    with svc.oauth.database() as db:
        owner = svc.auth.oauth_owner(db, cookie)
    if not owner:
        raise OAuthError('access_denied', '请先登录 Obi', 401)
    try:
        data = review(svc, owner, handle, body.get('decision'))
    except ValidationError as exc:
        raise OAuthError('invalid_request', str(exc)) from None
    h.send(dict(data, csrf=csrf), headers=NO_REFERRER)
