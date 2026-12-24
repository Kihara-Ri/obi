"""只记录已知操作和安全的标量摘要，绝不存储原始参数、响应、令牌或 URL 查询串。"""
import hashlib
import re
import time
from urllib.parse import urlsplit

from server import mcp_tools
from server.mcp import mcp_receipts, mcp_summary

TITLES = {
    '/api/clients/review': '审批操作计划',
    '/api/records': '保存副本', '/api/records/metadata': '更新资料', '/api/records/correction': '更正副本',
    '/api/sales': '保存销售', '/api/shipments': '更新包裹', '/api/reservations': '更新委托',
    '/api/clients/issue': '签发令牌', '/api/clients/revoke': '撤销连接', '/api/clients/rotate': '更换令牌',
    '/api/clients/scopes': '调整权限', '/api/inventory/domestic': '查询国内库存',
    '/api/listing/agent/package': '读取上架资料', '/api/listing/agent/receipts': '登记上架回执',
    '/api/trading/agent/orders': '登记订单', '/api/trading/agent/settlements': '登记到账',
    '/api/collection/purchases': '查询已购', '/api/collection/cd-albums': '查询 CD 目录',
    '/api/insight/profile': '读取采购画像', '/api/insight/evaluate': '评估采购候选',
    '/api/backup': '下载备份', '/api/export': '导出账本', '/api/restore': '恢复账本',
    '/api/restore-archive': '恢复备份', '/api/mcp/package': '下载上架资料', '/api/mcp/photo': '上传实物照片', '/api/bulk': '批量处理',
    '/api/state': '读取账本', '/api/sync/changes': '同步账本', '/api/clients': '查看连接',
}
PROTOCOL = {'initialize', 'server/discover', 'tools/list', 'tools/call', 'prompts/list', 'prompts/get',
            'resources/list', 'resources/read', 'ping', 'resources/templates/list'}
QUIET = {'/api/health', '/api/clients/activity', '/api/clients', '/api/sync/changes', '/api/state'}


def obj(value):
    return value if isinstance(value, dict) else {}


def begin(h):
    h.started = time.monotonic()
    h.source, h.actor, h.connection = '', '', ''
    h.activity_body = {}
    h.activity_done = False
    h.stage = ''
    h.target = {}
    h.operation_principal = None


def summary(args, result, target):
    values = obj(args.get('input', args))
    fields = []
    rid = target.get('id') or values.get('id') or result.get('id')
    if isinstance(rid, str) and re.fullmatch('[0-9a-f]{32}', rid):
        fields.append('副本 ' + rid)
    for label, value in [('原版本', target.get('revision', values.get('revision'))),
                         ('返回版本', result.get('revision')), ('共计', result.get('total'))]:
        if type(value) is int and 0 <= value < 10**12:
            fields.append(f'{label} {value}')
    plan = args.get('plan') or result.get('plan')
    if isinstance(plan, str) and len(plan) <= 128:
        fields.append('计划 ' + hashlib.sha256(plan.encode('utf-8', 'replace')).hexdigest()[:12])
    if result.get('verified') is True:
        fields.append('已回读核验')
    return ' · '.join(fields)


def finish(h, svc, data, status):
    if not hasattr(h, 'started') or h.activity_done:
        return
    h.activity_done = True
    from server import routes
    path = urlsplit(h.path).path
    is_mcp = path == '/mcp'
    if not is_mcp and not any(path in table for table in (routes.GET, routes.POST, routes.UPLOAD, routes.TOKEN_GET)):
        return
    if status < 400 and path in QUIET and (path != '/api/state' or h.source != '原生应用'):
        return
    body, result = h.activity_body, obj(data)
    error = status >= 400
    source = h.source or ('MCP' if is_mcp else 'API' if path in routes.TOKEN_GET else 'HTTP')
    actor = h.actor or ('未认证' if error else '公开入口')
    operation = h.command + ' ' + path
    title = TITLES.get(path, '读取资料' if h.command == 'GET' else '提交请求')
    args = body if path in {'/api/records', '/api/records/metadata', '/api/records/correction',
                            '/api/listing/agent/receipts'} and h.actor else {}
    if is_mcp:
        method = body.get('method')
        params = obj(body.get('params'))
        name = params.get('name')
        tool = mcp_tools.BY_NAME.get(name) if method == 'tools/call' and isinstance(name, str) else None
        operation = method if isinstance(method, str) and method in PROTOCOL else 'MCP'
        title = 'MCP 请求'
        if tool:
            operation, title = tool['name'], tool['title']
        args = obj(params.get('arguments')) if tool and h.actor else {}
        envelope = obj(result.get('result'))
        error = error or 'error' in result or bool(envelope.get('isError'))
        result = obj(envelope.get('structuredContent'))
    denied = status in (401, 403) or result.get('code') == 'insufficient_scope'
    outcome = '拒绝' if denied else '失败' if error else h.stage or '成功'
    if result.get('verified') is False:
        outcome = '核验异常'
    elif not error and not h.stage:
        if result.get('committed') is False or result.get('plan'):
            outcome = '已预览'
        elif result.get('committed') is True:
            outcome = '已提交'
        elif result.get('pending') is True:
            outcome = '待确认'
    if h.stage in ('已允许', '已拒绝'):
        title = '审批 · ' + mcp_tools.BY_NAME[h.target['kind']]['title']
        details_ref = h.target.get('review', '')
        args = {'plan': details_ref}
    details = [summary(args, result, h.target), 'HTTP ' + str(status)]
    blocked = ''
    if error and isinstance(result.get('message'), str):
        for prefix, reason in (('等待本人在 Obi', '尚未批准'), ('本人已拒绝该计划', '已拒绝计划'),
                               ('请先用 get_listing_package', '缺少当前资料'), ('引用无效或已过期', '引用无效或已过期')):
            if result['message'].startswith(prefix):
                blocked = reason
                details.append(reason)
                outcome = '已拦截'
                break
    if error and result.get('code') in ('conflict','invalid_argument','stale_revision','insufficient_scope',
                                         'not_found','module_off','internal','catalog_unavailable'):
        details.append(result['code'])
    event = dict(source=source, actor=actor, connection=h.connection, title=title, operation=operation,
                 outcome=outcome, detail=' · '.join(filter(None, details)), ms=round(1000 * (time.monotonic() - h.started)))
    if is_mcp and method == 'tools/call' and h.operation_principal and isinstance(data, dict):
        event['receiptOwner'] = mcp_receipts.owner(h)
        event['receipt'] = mcp_receipts.make(h, event, result, error, blocked)
        try:
            shown = mcp_summary.build(h, svc, obj(args.get('input', args)), result, error)
        except Exception:   # noqa: BLE001 — 摘要只供查看，出错不能影响已完成的操作
            shown = None
        return mcp_receipts.attach(data, svc.journal.append(event), event, shown)
    svc.journal.append(event)
