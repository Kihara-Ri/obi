"""同一次调用只生成一张回执。公开字段与日志关联，调用方指纹仅保留在服务端。"""
from collections import Counter
from hashlib import sha256
import json
import re

from domain import ValidationError
from . import mcp_presentation
from .mcp_schemas import READ, STR, obj, out

KEY = 'obi/receipt'
SUMMARY = 'obi/summary'
GUIDE = (
    '对话中主动汇报接口使用。调用前简述来源、对象和目的。每次调用后立即用普通文字展示回执的 line，'
    '格式为「图标 Obi MCP · 操作 · 状态 · 耗时」，保留行首单色图标和状态文字，不用彩色圆点。'
    '汇总和其他来源也用 ✓ 成功、✕ 失败、⊘ 拦截、… 待确认、↷ 跳过、◧ 部分完成、⚠︎ 异常。回执在第二段文本的 receipt 和 _meta 的 obi/receipt。'
    '同阶段批量调用合并为完成数/总数，失败、拦截、跳过、降级、待审批和核验异常逐项报告。默认隐藏回执编号，只有用户明确要求追溯时才另附对应的 receipt.id。'
    '预览、允许、提交和已核验严格区分。丢失回执时明确说明结果未确认，先回读，禁止编造成功或编号。'
    '需要核实时用 get_operation_receipts 查询原编号，区分查询本身和原操作。'
    '使用直接 API、浏览器、终端、外部服务或缓存时，另列真实来源和结果，不能称为 MCP 回执。'
    '切换途径前说明原因和影响，新增权限先征得同意，禁止绕过审批。不要输出密钥、原始参数或私人信息。' + mcp_presentation.GUIDE
)
STATES = {'成功':'success', '失败':'failed', '拒绝':'denied', '已拦截':'blocked', '已预览':'preview',
          '已提交':'committed', '回放':'replayed', '核验异常':'verification_failed', '待确认':'pending',
          '复用缓存':'cached', '已跳过':'skipped', '部分完成':'partial'}
ICONS = {'success': '✓', 'committed': '✓', 'failed': '✕', 'denied': '⊘', 'blocked': '⊘',
         'preview': '⌕', 'pending': '…', 'replayed': '↻', 'cached': '↶', 'skipped': '↷',
         'partial': '◧', 'verification_failed': '⚠︎'}
REASONS = {'login_required':'未登录', 'no_browser':'无浏览器', 'account_mismatch':'账号不符',
           'skipped':'主动跳过', 'incomplete':'核对不完整', 'verification':'需要验证', 'network':'网络异常',
           'conflict':'数据冲突', 'stale_revision':'版本冲突', 'insufficient_scope':'权限不足',
           'invalid_argument':'参数无效', 'module_off':'模块未启用', 'not_found':'未找到', 'internal':'处理失败'}


def owner(h):
    principal = getattr(h, 'operation_principal', None)
    if not principal:
        return None
    return sha256(json.dumps([principal, sorted(h.mcp_caller[1])]).encode()).hexdigest()


def make(h, event, result, error, blocked):
    name = event['operation']
    status, message = event['outcome'], ''
    if error:
        code = result.get('code')
        message = REASONS.get(code, '') if isinstance(code, str) else ''
        if status == '已拦截':
            message = blocked
    elif name == 'add_wanted' and result.get('coverFollowUp'):
        message = f"有 {len(result['coverFollowUp']['items'])} 张封面待补查，需核图并说明结果"
    elif name == 'get_operation_receipts':
        message = f"查到 {len(result['receipts'])} 项，{len(result['unavailable'])} 项不可用"
    elif name == 'prepare_xianyu_sync' and result.get('action') == 'reuse':
        status = '复用缓存'
    elif name == 'commit_xianyu_sync':
        attempt = result.get('lastAttempt') or {}
        original = {'skipped':'已跳过', 'partial':'部分完成', 'failed':'失败', 'complete':'已提交'}.get(attempt.get('result'), status)
        parts = [original] if status == '回放' else []
        if not parts:
            status = original
        parts.extend([REASONS.get(attempt.get('reason'), ''),
                      f"核对 {attempt['verified']}/{attempt['total']} 项，变更 {attempt['changed']} 项"])
        message = ' · '.join(filter(None, parts))
    elif result.get('approvalRequired'):
        message = '等待本人批准'
    if status == '核验异常':
        message = '已写入，请回读，勿重试'
    event['outcome'] = status
    receipt = dict(source='obi_mcp', tool=name, action=event['title'], status=STATES[status],
                   outcome=status, durationMs=event['ms'])
    if message:
        receipt['reason'] = message
    if not error:
        for field in ('total', 'revision', 'verified'):
            if type(result.get(field)) in (int, bool):
                receipt[field] = result[field]
        if type(h.target.get('revision')) is int:
            receipt['previousRevision'] = h.target['revision']
    return receipt


def public(row):
    r = dict(row['receipt'], id=row['id'], at=row['at'], persisted=True)
    r['icon'] = ICONS[r['status']]
    text = [r['icon'] + ' Obi MCP', r['action'], r['outcome']]
    if r.get('reason'):
        text.append(r['reason'])
    if 'total' in r:
        text.append(f"共 {r['total']} 项")
    if 'previousRevision' in r and 'revision' in r:
        text.append(f"v{r['previousRevision']} → v{r['revision']}")
    if r.get('verified') is True:
        text.append('已回读核验')
    r['line'] = ' · '.join([*text, str(r['durationMs']) + ' ms'])
    return r


def attach(data, row, event, summary=None):
    if row:
        receipt = public(row)
    else:
        receipt = dict(event['receipt'], persisted=False, icon='⚠︎')
        receipt['line'] = f"{receipt['icon']} Obi MCP · {receipt['action']} · {receipt['outcome']} · 审计未保存，请回读"
    envelope = data.get('result')
    if isinstance(envelope, dict) and isinstance(envelope.get('content'), list):
        envelope.setdefault('_meta', {})[KEY] = receipt
        extra = dict(receipt=receipt)
        if summary:
            envelope['_meta'][SUMMARY] = extra['summary'] = summary
        try:
            presentation = mcp_presentation.build(receipt, envelope.get('structuredContent') or {}, summary)
        except Exception:  # presentation is advisory; do not interrupt a finalized operation
            presentation = None
        if presentation:
            envelope['_meta'][mcp_presentation.KEY] = extra['presentation'] = presentation
        envelope['content'].append(dict(type='text', text=json.dumps(extra, ensure_ascii=False)))
    elif row:
        # 协议错误和 OAuth 403 保留原响应结构。
        return row['id']


def lookup(h, svc, args):
    ids = args.get('ids')
    if (set(args) != {'ids'} or not isinstance(ids, list) or not 1 <= len(ids) <= 50
            or any(not isinstance(i, str) or not re.fullmatch('[0-9a-f]{24}', i) for i in ids)
            or len(set(ids)) != len(ids)):
        raise ValidationError('请提供 1–50 个不同的回执编号，不含 #')
    found = svc.journal.receipts(owner(h), set(ids))
    items = [public(found[i]) for i in ids if i in found]
    return dict(receipts=items, counts=dict(Counter(r['status'] for r in items)),
                unavailable=[i for i in ids if i not in found])


def register(tool):
    return tool('get_operation_receipts', '核对操作回执', None,
                '按原编号查询当前连接、当前授权范围内的回执。counts 按执行状态统计。未找到或已轮换的记录列入 unavailable，不能推断成功。' + GUIDE,
                obj({'ids':dict(type='array', items=dict(STR, pattern='^[0-9a-f]{24}$'), minItems=1, maxItems=50,
                                uniqueItems=True)}, ['ids']),
                out(dict(receipts=dict(type='array', items={'type':'object'}), counts={'type':'object'},
                         unavailable=dict(type='array', items=STR)), ['receipts','counts','unavailable']), lookup, READ)
