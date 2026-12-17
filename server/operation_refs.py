"""Per-instance, short-lived opaque choices, write plans and replay receipts."""
import secrets
import time
from threading import RLock

from domain import ValidationError


class References:
    def __init__(self):
        self.lock = RLock()
        self.rows = {}

    def issue(self, principal, kind, value):
        with self.lock:
            now = int(time.time())
            while self.rows:
                oldest = next(iter(self.rows))
                if len(self.rows) < 4096 and self.rows[oldest]['expiresAt'] > now:
                    break
                del self.rows[oldest]
            ref = secrets.token_urlsafe(32)
            self.rows[ref] = dict(principal=principal, kind=kind, value=value, expiresAt=now + 600)
            return ref

    def read(self, principal, kind, ref):
        with self.lock:
            row = self.rows.get(ref) if isinstance(ref, str) else None
            if not row or row['expiresAt'] <= time.time() or row['kind'] != kind or row['principal'] != principal:
                raise ValidationError('引用无效或已过期，请重新查询并核对')
            return row

    def commit(self, principal, kind, ref, apply, check_replay=None):
        """调用方先持账本写锁。提交前复核引用，仅缓存成功回执。"""
        with self.lock:
            row = self.read(principal, kind, ref)
            if 'receipt' not in row:
                row['receipt'] = apply(row['value'])
            elif check_replay:
                check_replay(row['receipt'])
            return row['receipt']


def fields(data, required, optional=()):
    if not isinstance(data, dict) or not set(required) <= data.keys() <= set(required) | set(optional):
        raise ValidationError('字段不正确，请按最新工具定义调用')
