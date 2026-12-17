"""按业务组合 MCP 工具。发现、授权挑战和调用共用权限判断。"""
from . import mcp_choices, mcp_insights, mcp_inventory, mcp_library, mcp_purchase as purchase, mcp_trading
from . import mcp_wanted, mcp_xianyu, mcp_receipts
from .agent_auth import missing_scope
from .mcp_schemas import WRITE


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


def describe(t, *, native=False):
    result = {k: t[k] for k in ('name', 'title', 'description', 'inputSchema', 'outputSchema', 'annotations', '_meta') if k in t}
    if not native and '_meta' not in result:
        result['_meta'] = mcp_choices.UI
    if native and '_meta' in result:
        from .mcp_apps import native_tool
        return native_tool(result)
    return result
