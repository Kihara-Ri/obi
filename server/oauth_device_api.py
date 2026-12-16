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
    expires = device.review(svc.oauth, root, handle, cookie)
    h.send(dict(clientId=device.client_id(root), name=device.NAME, purpose='查询和修改委托',
                userCode=device.check_code(handle), expiresAt=expires, csrf=csrf,
                onceSeconds=ACCESS_TTL, renewable=True,
                scopes=[dict(id=s, label=protocol.SCOPE_INFO[s][0], effect=protocol.SCOPE_INFO[s][1],
                             write=s in protocol.WRITE_SCOPES) for s in device.SCOPE.split()]), headers=NO_REFERRER)
