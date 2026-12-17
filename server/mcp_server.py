"""MCP 入口 POST /mcp（D-051）：Streamable HTTP 传输的无状态、纯 JSON 实现，只用标准库。

鉴权沿用对外令牌（D-050）：Bearer 令牌决定能看到哪些工具和提示模板。不开 SSE 流（GET /mcp 返回 405），
不发会话 id；每个请求独立处理。工具出错以 isError 结果返回给 Agent，structuredContent 带 code / retryable / hint
（mcp_errors）。
"""
import json
import traceback

from audit_actor import acting_as
from domain import ValidationError
from . import mcp_activity, mcp_apps, mcp_errors, mcp_prompts, mcp_protocol, mcp_tools, mcp_choices
from . import oauth_api
from .mcp_wanted_flow import INSTRUCTIONS as WANTED, missing
from .oauth_protocol import CONNECT_SCOPE
from .agent_auth import any_enabled, caller
from .mcp_protocol import LEGACY_VERSIONS, PROTOCOL_META, SUPPORTED_VERSIONS, RpcError
from .version import version

BASE_INSTRUCTIONS = (
    'Obi 提供唱片收藏和二手交易的业务工具。按本次任务的目标和范围，自主选择、组合已授权的工具，'
    '复用已核实的结果。场景模板是可选的任务起点。' + mcp_prompts.GUIDE +
    '向用户说明正在做的业务任务和处理对象，完成时交付结果、待确认项及实际写入；'
    '只有在解释阻碍时才需要说明调用细节。只准备上架资料时，以交付草稿和选图为终点。' + mcp_prompts.LISTING_STYLE +
    '写入须在本次任务要求的范围内。交易写入只提交已核实的事实，可原样重试。'
    '副本更正使用当前副本版本。有多个副本而证据不足时请用户确认，遇到版本冲突先核对。'
    '收到截图先由你识别可见文字。委托只认作品，到货才调用 search_editions 核版，逐字段记录依据。核实后可用 save_listing_copy 保存文案，不发布。金额按指定币种传字符串，日期 YYYY-MM-DD。')
INSTRUCTIONS = (BASE_INSTRUCTIONS + mcp_choices.GUIDE + WANTED + '单纯找货不登记。仅在要求加入清单且归属不明时，调用 choose_wanted_target 弹出选项让用户点选；'
    '为委托找到货时调用 show_find 让用户点选确认，不替用户选择。')

def authorize_mcp(h, svc):
    scheme, _, token = h.headers.get('Authorization', '').partition(' ')
    h.mcp_oauth, h.native_choices = None, False
    found = caller(svc, token) if scheme.lower() == 'bearer' else None
    if found:
        from .agent_clients import digest
        h.wanted_principal = ('token', found[0], digest(token))
        h.mcp_caller, h.mcp_actor = found, f'MCP · {found[0]}'
        mcp_activity.seen('client:' + found[0])
        return True
    root = oauth_api.ready(h, svc)
    if root:
        grant = svc.oauth.access(token, root + oauth_api.RESOURCE) if scheme.lower() == 'bearer' and token else None
        if grant:
            h.native_choices = grant['redirect'] == 'https://chatgpt.com/connector_platform_oauth_redirect'
            h.wanted_principal = ('grant', grant['client'], grant['id'])
            h.mcp_oauth = (root, grant['id'])
            h.mcp_caller = (grant['client'], frozenset(grant['scopes'].split()))
            h.mcp_actor = f"MCP · {grant['name'] or '网页授权的客户端'}"
            mcp_activity.seen('grant:' + grant['id'])
            return True
        auth = oauth_api.challenge(root, 'invalid_token' if token else None, CONNECT_SCOPE)
    elif any_enabled(svc):
        auth = {'WWW-Authenticate': 'Bearer'}
    else:
        h.send({'error': 'MCP 未启用：请先绑定 Obi 动态码或签发兼容令牌'}, 404)
        return False
    h.send({'error': '需要 Obi 授权'}, 401, headers=auth)
    return False


def server_info(root=None):
    info = {'name': 'obi', 'title': 'Obi 唱片账本', 'version': version()}
    if root and root.startswith('https://'):
        info.update(websiteUrl=root, icons=[{'src': root + '/icon-192.png', 'mimeType': 'image/png', 'sizes': ['192x192']}])
    return info


def describe_server():
    return {'capabilities': {'tools': {'listChanged': False}, 'prompts': {'listChanged': False},
                             'resources': {'listChanged': False},
                             'extensions': {'io.modelcontextprotocol/ui': {'mimeTypes': [mcp_apps.MIME]}}},
            'instructions': INSTRUCTIONS}


def initialize(params, root=None):
    asked = params.get('protocolVersion')
    return {'protocolVersion': asked if asked in LEGACY_VERSIONS else LEGACY_VERSIONS[1],
            'serverInfo': server_info(root), **describe_server()}


def tool_result(data, error=False):
    text = data if isinstance(data, str) else json.dumps(data, ensure_ascii=False)
    out = {'content': [{'type': 'text', 'text': text}], 'isError': error}
    if isinstance(data, dict):   # 出错时也带结构化内容（如版本冲突附副本现状），文字里是同一份 JSON
        out['structuredContent'] = data
    return out


def call_tool(h, svc, scopes, params):
    from .routes import WRITE_LOCK
    name = params.get('name')
    if not isinstance(name, str):
        raise RpcError(-32602, '工具名需为字符串')
    t = mcp_tools.BY_NAME.get(name)
    if not t:
        raise RpcError(-32602, f"未知工具：{params.get('name')}")
    if needed := missing(t, scopes):
        return tool_result(mcp_errors.error('insufficient_scope', f"这个连接没有 {needed} 权限，不能调用 {t['name']}",
                                            scope=needed), True)
    args = params.get('arguments', {})
    if not isinstance(args, dict):
        raise RpcError(-32602, 'arguments 需为对象')
    try:
        with acting_as(getattr(h, 'mcp_actor', None)):
            if t['lock']:
                with WRITE_LOCK:
                    call = t['run'](h, svc, args)
            else:
                call = t['run'](h, svc, args)
    except mcp_tools.ToolError as e:
        return tool_result(e.data, True)
    except Exception as e:   # noqa: BLE001 — 业务异常按类型给 code，其余记日志后报 internal
        found = mcp_errors.from_exception(e)
        if found['code'] == 'internal':
            traceback.print_exc()
        return tool_result(found, True)
    if not isinstance(call, mcp_tools.Capture):
        return tool_result(call)
    if call.status != 200:
        message = call.data.get('error') if isinstance(call.data, dict) else None
        return tool_result(mcp_errors.from_status(call.status, message), True)
    return tool_result(call.data)


def get_prompt(scopes, params):
    name = params.get('name')
    arguments = params.get('arguments', {})
    if not isinstance(name, str) or not isinstance(arguments, dict):
        raise RpcError(-32602, '提示模板名需为字符串，参数需为对象')
    p = mcp_prompts.BY_NAME.get(name)
    if not p or not p['scopes'] <= scopes:
        raise RpcError(-32602, f"未知提示模板：{params.get('name')}")
    try:
        return mcp_prompts.render(p, arguments)
    except ValidationError as e:
        raise RpcError(-32602, str(e)) from None


def dispatch(h, svc, method, params, modern):
    scopes = h.mcp_caller[1]
    native = getattr(h, 'native_choices', False)
    if method == ('server/discover' if modern else 'initialize'):
        info = ({'supportedVersions': list(SUPPORTED_VERSIONS), **describe_server()}
                if modern else initialize(params, svc.public_origin))
        if native:
            info['instructions'] = BASE_INSTRUCTIONS + WANTED + mcp_choices.NATIVE
        return info
    if method == 'ping': return {}
    if method == 'tools/list':
        return {'tools': [mcp_tools.describe(t, native=native) for t in mcp_tools.visible(scopes)]}
    if method == 'tools/call':
        return call_tool(h, svc, scopes, params)
    if method == 'prompts/list':
        return {'prompts': [mcp_prompts.describe(p) for p in mcp_prompts.visible(scopes)]}
    if method == 'prompts/get':
        return get_prompt(scopes, params)
    if method == 'resources/list':        # 对话卡片（MCP Apps）：静态页面，不含账本数据
        return mcp_apps.list_resources() if mcp_tools.visible(scopes) else {'resources': []}
    if method == 'resources/read':
        return mcp_apps.read_resource(params)
    if method == 'resources/templates/list': return {'resourceTemplates': []}
    raise RpcError(-32601, f'不支持的方法：{method}')


def api_mcp(h, svc, body):
    method, params, rid = body.get('method'), body.get('params', {}), body.get('id')
    modern = mcp_protocol.is_modern(h.headers, method, params)
    try:
        mcp_protocol.validate_version(h.headers)
        if body.get('jsonrpc') != '2.0' or (method is None and rid is None):
            raise RpcError(-32600, '无效的 JSON-RPC 请求')
        if not modern:
            if 'id' not in body or method is None:   # 旧版通知或客户端发来的响应
                return h.send(b'', 202)
            params = params or {}
        if not isinstance(method, str) or not isinstance(params, dict):
            raise RpcError(-32600, '无效的 JSON-RPC 请求')
        if modern:
            if 'id' in body and type(rid) not in (str, int):
                raise RpcError(-32600, 'JSON-RPC 请求 ID 需为字符串或整数')
            mcp_protocol.validate_modern(h.headers, method, params)
            if 'id' not in body:
                return h.send(b'', 202)
        if h.mcp_oauth and method == 'tools/call':
            name = params.get('name')
            t = mcp_tools.BY_NAME.get(name) if isinstance(name, str) else None
            if t and (needed := missing(t, h.mcp_caller[1])):
                headers = oauth_api.challenge(h.mcp_oauth[0], 'insufficient_scope', needed)
                return h.send({'error': 'insufficient_scope'}, 403, headers=headers)
        result = dispatch(h, svc, method, params, modern)
    except RpcError as e:
        status, error = e.response(modern)
        reply = {'jsonrpc': '2.0', 'error': error}
        if not modern or type(rid) in (str, int):
            reply['id'] = rid
        return h.send(reply, status)
    if modern:
        result.update(resultType='complete', _meta={PROTOCOL_META + 'serverInfo': server_info(svc.public_origin)})
    h.send({'jsonrpc': '2.0', 'id': rid, 'result': result})
