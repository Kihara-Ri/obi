"""MCP 列表工具统一翻页：参数 cursor，结果 total + nextCursor（null 为最后一页）。

游标是不透明字符串，只在同一个工具里有效。底层 HTTP 接口仍用 offset；兼容旧调用，offset 也照收。
副本类列表补齐同一套基础字段：id、revision、status（held/in_transit/sale_pending/resold/removed）、
location（domestic/overseas/null）、catalogNumber、barcode。
"""
import base64
from contextlib import closing
import json

from domain import ValidationError
from .agent_reads import copy_view

BASE = ('id', 'revision', 'status', 'location', 'catalogNumber', 'barcode')


class CursorError(ValidationError):
    pass


def encode(tool, offset):
    return base64.urlsafe_b64encode(f'{tool}:{offset}'.encode()).decode().rstrip('=')


def decode(tool, cursor):
    try:
        name, _, offset = base64.urlsafe_b64decode(cursor + '=' * (-len(cursor) % 4)).decode().partition(':')
        if name == tool and offset.isdigit():
            return int(offset)
    except (ValueError, UnicodeDecodeError):
        pass
    raise CursorError('cursor 无效或不属于这个工具')


def _start(tool, args):
    cursor, offset = args.pop('cursor', None), args.pop('offset', None)
    if cursor is not None:
        if not isinstance(cursor, str):
            raise CursorError('cursor 需为字符串')
        return decode(tool, cursor)
    if offset is not None and (type(offset) is not int or offset < 0):
        raise ValidationError('offset 需为非负整数')
    return offset or 0


def with_base(svc, items):
    ids = [item['id'] for item in items if isinstance(item.get('id'), str)]
    if not ids:
        return items
    with closing(svc.store.connect()) as db:
        rows = db.execute(f"SELECT id, data FROM records WHERE id IN ({','.join('?' * len(ids))})", ids).fetchall()
    found = {row['id']: copy_view(json.loads(row['data'])) for row in rows}
    return [{**item, **{k: found[item['id']][k] for k in BASE}} if item.get('id') in found else item for item in items]


def paged(tool, key, run, page=None, copies=True):
    """包一层：cursor → offset 交给 run；结果统一为 {key: [...], total, nextCursor, …其余字段}。
    page 给定时 run 一次返回全部，这里切页（全库 CD 目录）。"""
    def wrapped(h, svc, args):
        args = dict(args)
        start = _start(tool, args)
        if page is None and start:
            args['offset'] = start
        call = run(h, svc, args)
        data = getattr(call, 'data', call)
        if getattr(call, 'status', 200) != 200 or not isinstance(data, dict):
            return call
        data = dict(data)
        items = data.pop(key)
        total = data.pop('total', None)
        if total is None and page is None:
            total = data.pop('totalCopies', None)
        following = data.pop('nextOffset', None)
        if page is not None:
            total, following = len(items), (start + page if start + page < len(items) else None)
            items = items[start:start + page]
        if copies:
            items = with_base(svc, items)
        return {key: items, 'total': total, 'nextCursor': None if following is None else encode(tool, following), **data}
    return wrapped
