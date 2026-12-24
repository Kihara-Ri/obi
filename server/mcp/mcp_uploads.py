"""Agent 上传实物照片：工具发限时地址，照片字节直接传到 Obi，不经过对话。

地址里的 t 是一次性引用，绑定连接和暂存编号，10 分钟过期，只能往暂存区写一张照片，不动账本。
随后由 manage_copy_details 按暂存编号入库，校验与界面上传相同（photo_uploads）。
"""
import secrets
import time

from domain import ValidationError
from photo_uploads import MAX_BYTES, stage
from server.handlers.http_params import query
from .mcp_files import base_url
from server.operations.operation_refs import fields

PATH = '/api/mcp/photo'
SCOPES = {'stock:write', 'ledger:read'}


def start(h, svc, args):
    fields(args, [], ['count'])
    count = args.get('count', 1)
    if not 1 <= count <= 9:
        raise ValidationError('一次可上传 1–9 张照片')
    value = lambda upload: dict(upload=upload, connection=h.connection, actor=h.actor)
    uploads = []
    for _ in range(count):
        upload = secrets.token_hex(16)
        ref = svc.operation_refs.issue(h.operation_principal, 'photo', value(upload))
        uploads.append(dict(upload=upload, url=f'{base_url(h, svc)}{PATH}?t={ref}'))
    return dict(uploads=uploads, method='POST', contentType='application/octet-stream', maxBytes=MAX_BYTES,
                expiresAt=int(time.time()) + 600)


def active(svc, principal):
    kind, client, key = principal
    if kind == 'token':
        return svc.agent_clients.has_scopes(key, client, SCOPES)
    return bool(svc.oauth) and all(svc.oauth.grant_active(key, svc.public_origin + '/mcp', s) for s in SCOPES)


def access(h, svc):
    """地址本身就是凭据，但连接被撤销或降权后立即失效。"""
    refs = svc.operation_refs
    with refs.lock:
        row = refs.rows.get(query(h).get('t', ''))
    if not row or row['kind'] != 'photo' or row['expiresAt'] <= time.time() or not active(svc, row['principal']):
        h.send({'error': '上传地址无效或已过期，请重新调用 start_photo_upload'}, 403)
        return False
    h.source, h.actor, h.connection = '照片上传', row['value']['actor'], row['value']['connection']
    h.photo_upload = row['value']['upload']
    return True


def api_mcp_photo(h, svc, path):
    upload = getattr(h, 'photo_upload', None)
    if not upload:
        raise ValidationError('上传地址无效')
    h.send(dict(upload=upload, bytes=stage(svc.store.path.parent, path, upload)['bytes']))
