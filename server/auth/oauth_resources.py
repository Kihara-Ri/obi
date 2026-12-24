"""OAuth 资源、可信授权源与 Bearer 发现头。"""
import re
from urllib.parse import urlsplit

from .oauth_store import OAuthError

RESOURCE = '/mcp'
APP_RESOURCE = '/api'
RESOURCE_METADATA = '/.well-known/oauth-protected-resource/mcp'
APP_METADATA = '/.well-known/oauth-protected-resource/api'


def origin(h, svc):
    if not svc.oauth or not svc.auth:
        return None
    host = h.headers.get('Host', '')
    if svc.public_origin:
        return svc.public_origin if host == urlsplit(svc.public_origin).netloc else None
    if re.fullmatch(r'(127\.0\.0\.1|localhost|\[::1\])(?::[0-9]{1,5})?', host) and h.client_address[0] in ('127.0.0.1', '::1'):
        return 'http://' + host
    return None


def ready(h, svc):
    root = origin(h, svc)
    if root:
        with svc.oauth.database() as db:
            if svc.auth.oauth_owner(db):
                return root
    return None


def available_resources(svc, root):
    return (root + RESOURCE, root + APP_RESOURCE) if root == svc.public_origin else (root + RESOURCE,)


def requested_resource(svc, root, params):
    resource = params.get('resource')
    if resource not in available_resources(svc, root):
        raise OAuthError('invalid_target')
    return resource


def challenge(root, error=None, scope=None, *, metadata=RESOURCE_METADATA):
    attrs = {}
    if root:
        attrs['resource_metadata'] = root + metadata
    if error:
        attrs['error'] = error
    if scope:
        attrs['scope'] = scope
    return {'WWW-Authenticate': 'Bearer ' + ', '.join(f'{k}="{v}"' for k, v in attrs.items())}
