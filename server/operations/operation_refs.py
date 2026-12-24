"""Per-instance, short-lived opaque choices, write plans and replay receipts."""
import secrets
import time
from threading import RLock

from domain import ValidationError


class References:
    def __init__(self):
        self.lock = RLock()
        self.rows = {}
        self.packages = {}

    def package(self, principal, manifest, *, require=False):
        """资料读取凭证仅留在本实例，绑定身份、副本和版本。"""
        key = (principal, manifest['id'], manifest['revision'])
        with self.lock:
            now = time.time()
            if require:
                if self.packages.get(key, 0) <= now:
                    raise ValidationError('请先用 get_listing_package 读取此副本当前版本的资料，再预览文案')
                return
            if len(self.packages) >= 4096:
                self.packages.pop(next(iter(self.packages)))
            self.packages[key] = now + 600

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

    def review(self, row, h, values, preview):
        with self.lock:
            row['review'] = dict(id=secrets.token_hex(16), actor=h.actor, connection=h.connection,
                                 values=values, preview=preview)
            row['decision'] = 'pending'

    def require_approval(self, row):
        if row.get('decision') == 'pending':
            raise ValidationError('等待本人在 Obi 设置 → 高级 → MCP 服务 → 全部活动 中确认，尚未写入')
        if row.get('decision') == 'deny':
            raise ValidationError('本人已拒绝该计划，未写入')

    def commit(self, principal, kind, ref, apply, check_replay=None):
        """调用方先持账本写锁。提交前复核引用，仅缓存成功回执。"""
        with self.lock:
            row = self.read(principal, kind, ref)
            self.require_approval(row)
            if 'receipt' not in row:
                row['receipt'] = apply(row['value'])
            elif check_replay:
                check_replay(row['receipt'])
            return row['receipt']


def fields(data, required, optional=()):
    if not isinstance(data, dict) or not set(required) <= data.keys() <= set(required) | set(optional):
        raise ValidationError('字段不正确，请按最新工具定义调用')
