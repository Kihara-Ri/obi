"""按实例保存脱敏操作事件。独立于账本恢复与导出，不提供修改和删除接口。"""
import json
import logging
import os
import secrets
import threading
import time

from domain import ValidationError
from server.handlers.http_params import query

PAGE = 15
LIMIT = 2 * 1024 * 1024


class Journal:
    def __init__(self, directory):
        self.path = directory / 'operations.jsonl'
        self.previous = directory / 'operations.previous.jsonl'
        self.lock = threading.Lock()
        self.incomplete = False

    def append(self, event):
        row = dict(event, id=secrets.token_hex(12), at=int(time.time()))
        raw = (json.dumps(row, ensure_ascii=True, separators=(',', ':')) + '\n').encode()
        try:
            with self.lock:
                if self.path.exists() and self.path.stat().st_size >= LIMIT:
                    self.path.replace(self.previous)
                with os.fdopen(os.open(self.path, os.O_CREAT | os.O_WRONLY | os.O_APPEND, 0o600), 'ab') as f:
                    f.write(raw)
            return row
        except OSError:
            self.incomplete = True
            logging.exception('操作记录写入失败')

    def system(self, title, ok=True):
        self.append(dict(source='系统', actor='Obi', title=title, operation='system', ms=0,
                         outcome='成功' if ok else '失败', detail=''))

    def _rows(self):
        for path in (self.path, self.previous):
            if not path.exists():
                continue
            for line in reversed(path.read_bytes().splitlines()):
                try:
                    yield json.loads(line)
                except ValueError:
                    self.incomplete = True

    def receipts(self, owner, ids):
        found = {}
        if owner:
            with self.lock:
                for row in self._rows():
                    if row.get('receiptOwner') == owner and row['id'] in ids:
                        found[row['id']] = row
                        if len(found) == len(ids):
                            break
        return found

    def last_used(self):
        found = {}
        with self.lock:
            for row in self._rows():
                if row.get('connection') and row['at'] > found.get(row['connection'], 0):
                    found[row['connection']] = row['at']
        return found

    def page(self, connection='', before=''):
        rows = []
        with self.lock:
            for row in self._rows():
                if connection and row.get('connection') != connection:
                    continue
                if before:
                    if row['id'] == before:
                        before = ''
                    continue
                row.pop('connection', None)
                row.pop('receiptOwner', None)
                if row.pop('receipt', None):
                    row['detail'] += ' · 回执 #' + row['id']
                rows.append(row)
                if len(rows) > PAGE:
                    return dict(items=rows[:PAGE], next=rows[PAGE-1]['id'], incomplete=self.incomplete)
        return dict(items=rows, next=None, incomplete=self.incomplete or bool(before))


def api_activity(h, svc):
    if not svc.auth or not svc.auth.configured():
        return h.send({'error': '请先绑定所有者'}, 403)
    args = query(h)
    if args.keys() - {'connection', 'before'} or any(len(v) > 300 for v in args.values()):
        raise ValidationError('活动记录查询条件无效')
    page = svc.journal.page(**args)
    page['pending'] = [] if args.get('before') else pending(svc, args.get('connection'))
    h.send(page)


def pending(svc, connection):
    from .mcp_tools import BY_NAME
    from server.operations.review_summary import describe
    refs = svc.operation_refs
    with refs.lock:
        items = []
        for row in reversed(refs.rows.values()):
            if row.get('decision') != 'pending' or row['expiresAt'] <= time.time():
                continue
            review = row['review']
            if connection and review['connection'] != connection:
                continue
            # Only the owner can see this in-memory preview. Never include credentials or the commit handle.
            items.append(dict(id=review['id'], actor=review['actor'], title=BY_NAME[row['kind']]['title'],
                              summary=describe(row['kind'], review), expiresAt=row['expiresAt']))
            if len(items) == 20:
                break
        return items


def api_review(h, svc, body):
    from server.operations.operation_refs import fields
    if not svc.auth or not svc.auth.configured():
        return h.send({'error': '请先绑定所有者'}, 403)
    fields(body, ['id', 'decision'])
    if body['decision'] not in ('allow', 'deny') or not isinstance(body['id'], str):
        raise ValidationError('请选择允许或拒绝')
    refs = svc.operation_refs
    with refs.lock:
        for ref, row in refs.rows.items():
            if row.get('review', {}).get('id') != body['id']:
                continue
            if row['expiresAt'] <= time.time() or row.get('decision') != 'pending':
                raise ValidationError('计划已审批或已过期')
            row['decision'] = body['decision']
            h.stage = '已允许' if body['decision'] == 'allow' else '已拒绝'
            h.target = {'review': ref, 'kind': row['kind']}
            break
        else:
            raise ValidationError('计划无效')
    h.send({'ok': True})
