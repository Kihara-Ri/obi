"""服务器账本 POST 的幂等守卫与原始 JSON 响应重放。"""
import hashlib
import json
import re
from datetime import datetime
from time import time

from domain import ConflictError, ValidationError
import op_receipt
from . import write_control

# 只有业务事务能登记回执的接口才接受请求头。
SUPPORTED = frozenset({
    '/api/records', '/api/records/metadata', '/api/records/correction', '/api/bulk',
    '/api/sales', '/api/sale-action', '/api/sale-update', '/api/shipments',
    '/api/shipment-action', '/api/shipment-update', '/api/listing/details',
    '/api/reservations', '/api/purchase-drafts/discard', '/api/album-favorites',
    '/api/showcase/groups', '/api/modules', '/api/restore', '/api/artists/bind',
    '/api/artists/work-link', '/api/artists/work-unlink', '/api/twins/disc-calibration',
})
KEY = re.compile(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}')


class _BufferedHandler:
    """等处理函数完成后再发送，避免保存回执失败时写出第二份 HTTP 响应。"""
    def __init__(self, handler):
        self.handler = handler
        self.response = None

    def __getattr__(self, name):
        return getattr(self.handler, name)

    def send(self, data, status=200, **options):
        self.response = (data, status, options)


def _invoke(h, svc, fn, needs_lock, body):
    write_control.invoke(fn, needs_lock, h, svc, body)


def send_post_error(h, error):
    if isinstance(error, ConflictError):
        return h.send({'error': str(error)}, 409)
    if isinstance(error, (ValidationError, ValueError, TypeError, KeyError)):
        return h.send({'error': str(error)}, 400)
    import traceback
    traceback.print_exception(error)
    return h.send({'error': '保存失败，请重试；输入内容仍保留'}, 500)


def _replay(operation, receipt):
    if (receipt['path'], receipt['body_hash']) != (operation.path, operation.body_hash):
        return {'error': '同一操作标识对应了不同的请求'}, 422, {}
    options = {'headers': {'Idempotent-Replay': 'true'}}
    if receipt['status']:
        return receipt['response'].encode('utf-8'), receipt['status'], options
    return {'ok': True, 'replayed': True}, 200, options


def _execute(h, svc, operation, fn, needs_lock, body):
    write_control.recover(svc)
    receipt = svc.store.operation_receipt(operation.key)
    if receipt is not None:
        return _replay(operation, receipt)

    buffered = _BufferedHandler(h)
    try:
        with op_receipt.recording(operation):
            _invoke(buffered, svc, fn, needs_lock, body)
    except op_receipt.ReceiptExists:
        receipt = svc.store.operation_receipt(operation.key)
        if receipt is None:
            raise
        return _replay(operation, receipt)
    except op_receipt.MultipleTransactions:
        pass  # 当前事务已回滚，由下方统一返回错误并保存到已提交的回执。
    except Exception as error:
        send_post_error(buffered, error)

    if operation.multiple_transactions:
        buffered.send({'error': '操作跨越多个账本事务，请同步账本后核对'}, 500)
    data, status, options = buffered.response
    success = 200 <= status < 300
    if success or operation.connection is not None:
        response = data.decode('utf-8') if isinstance(data, bytes) else json.dumps(data, ensure_ascii=False)
        saved = svc.store.save_operation_response(operation, status, response)
        if success and not saved:
            raise RuntimeError('操作缺少已提交的回执')
        data = response.encode('utf-8')
    return data, status, options


def _occurred_at(h):
    """离线操作带上发生时刻（Unix 秒），只影响 createdAt 与审计时间。未来或无效的值按收到时计。"""
    text = h.headers.get('Operation-Time') or ''
    if not re.fullmatch(r'[0-9]{9,11}', text) or int(text) > time():
        return None
    return datetime.fromtimestamp(int(text))


def dispatch(h, svc, path, raw, body, fn, needs_lock, *, session_json):
    key = h.headers.get('Idempotency-Key') if session_json else None
    if key is None:
        write_control.recover(svc)
        return _invoke(h, svc, fn, needs_lock, body)
    if not KEY.fullmatch(key) or len(h.headers.get_all('Idempotency-Key')) != 1:
        return h.send({'error': '操作标识必须是 UUID'}, 400)
    if path not in SUPPORTED:
        return h.send({'error': '此接口不支持操作标识'}, 400)
    key = key.lower()
    if not svc.pending_writes.claim(key):
        return h.send({'error': '同一操作正在处理'}, 409)
    try:
        operation = op_receipt.Operation(key, path, hashlib.sha256(raw).hexdigest(),
                                         occurred_at=_occurred_at(h))
        data, status, options = _execute(h, svc, operation, fn, needs_lock, body)
    finally:
        svc.pending_writes.release(key)
    h.send(data, status, **options)
