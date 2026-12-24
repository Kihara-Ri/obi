"""按业务组合 MCP 工具。发现、授权挑战和调用共用权限判断。"""
from server.mcp import mcp_choices, mcp_insights, mcp_inventory, mcp_library, mcp_purchase as purchase, mcp_trading
from server.mcp import mcp_wanted, mcp_xianyu, mcp_receipts
from server.auth.agent_auth import missing_scope
from server.mcp.mcp_schemas import WRITE


def tool(name, title, scope, description, schema, output, run, hints, lock=False, meta=None):
    return {'name': name, 'title': title, 'scope': scope, 'description': description, 'inputSchema': schema,
            'outputSchema': output, 'annotations': {'title': title, **hints}, 'run': run, 'lock': lock,
            **({'_meta': meta} if meta else {})}


TOOLS = [
    *mcp_insights.tools(tool),
    *mcp_inventory.tools(tool),
    *mcp_trading.tools(tool),
    tool('draft_purchase', '记一笔待确认买入', purchase.SCOPE, purchase.DESCRIPTION, purchase.INPUT, purchase.OUTPUT,
         purchase.draft_purchase, {**WRITE, 'idempotentHint': True}, lock=True),
    *mcp_wanted.tools(tool),
    *mcp_xianyu.tools(tool),
    *mcp_library.tools(tool),
    mcp_choices.register(tool),
    mcp_receipts.register(tool),
]
BY_NAME = {t['name']: t for t in TOOLS}


if len(TOOLS) != len(BY_NAME):
    raise ValueError('MCP 工具名称重复')


def missing(tool, scopes):
    if not tool['scope']:
        return None if any(t['scope'] and not missing(t, scopes) for t in TOOLS) else 'mcp:connect'
    return missing_scope(tool['scope'], scopes)


def visible(scopes):
    return [t for t in TOOLS if not missing(t, scopes)]


def _confirms_only(t):
    """只用卡片确认提交的写工具。点选类是只读工具，卡片私有操作另有 visibility。"""
    return not t['annotations'].get('readOnlyHint') and 'visibility' not in t['_meta']['ui']


def describe(t, *, native=False, direct=False):
    """卡片只给要用户点选的工具：Claude 桌面端显示不出卡片，挂了每次调用都报错（I-024）。
    direct 为完整管理连接，写入不必点确认（D-070），确认卡片也不挂。"""
    result = {k: t[k] for k in ('name', 'title', 'description', 'inputSchema', 'outputSchema', 'annotations', '_meta') if k in t}
    if direct and not native and '_meta' in result and _confirms_only(t):
        result.pop('_meta')
    if native and '_meta' in result:
        from .mcp_apps import native_tool
        return native_tool(result)
    return result
