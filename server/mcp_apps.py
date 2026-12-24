"""MCP Apps（io.modelcontextprotocol/ui，规范 2026-01-26）：对话里的选项卡片。

渲染工具在 _meta.ui.resourceUri 指向 CARD；客户端用 resources/read 取回一份完整 HTML（mcp_ui/ 下的
card.html 内联 card.css、card.js），在沙箱 iframe 里显示，经 postMessage 的 JSON-RPC 桥调用 Obi 工具。
卡片不加载任何外部资源（默认 CSP 即可），封面不显示。不支持 MCP Apps 的客户端不读这个资源，照常用工具结果。
"""
from functools import lru_cache
from pathlib import Path

from server.mcp.mcp_protocol import RpcError

CARD = 'ui://obi/card-v3.html'   # 卡片改动后换地址，免得客户端继续用缓存的旧页面
NATIVE = ('凡需用户做选择，用客户端原生选项框（如 request_user_input_async 或 request_user_input）提供可点击的具体选项，'
          '不要让用户打字、回复编号或重复已说明的决定。选项不足时分页。取消、未选或超时均不操作。')
OLD_CARDS = ('ui://obi/choices-v2.html', 'ui://obi/wanted-card.html')
MIME = 'text/html;profile=mcp-app'
HERE = Path(__file__).with_name('mcp_ui')
RESOURCE = {'uri': CARD, 'name': 'obi-wanted-card', 'title': 'Obi 选项卡片',
            'description': '查看操作回执，找盘时点选作品和客户，到货后核对实物和账本', 'mimeType': MIME}


@lru_cache(maxsize=1)
def card_html():
    page = (HERE / 'card.html').read_text(encoding='utf-8')
    page = page.replace('/*CHOICES*/', (HERE / 'choices.js').read_text(encoding='utf-8'))
    return (page.replace('/*CARD_CSS*/', (HERE / 'card.css').read_text(encoding='utf-8'))
                .replace('/*CARD_JS*/', (HERE / 'card.js').read_text(encoding='utf-8')))


def list_resources():
    return {'resources': [RESOURCE]}


def read_resource(params):
    if params.get('uri') not in (CARD, *OLD_CARDS):
        raise RpcError(-32002, f"未知资源：{params.get('uri')}")
    return {'contents': [{'uri': params['uri'], 'mimeType': MIME, 'text': card_html(),
                          '_meta': {'ui': {'prefersBorder': True}}}]}


def native_tool(tool):
    """ChatGPT 网页版用原生选项框。仅调整展示，不把卡片私有操作暴露给模型。"""
    ui = tool['_meta'].get('ui', {})
    if ui.get('visibility') == ['app']:
        return tool
    tool.pop('_meta')
    tool['description'] = {
        'choose_wanted_target': '返回真实客户和委托，用原生单选框提供归属和暂不写入选项。未点选不写入。',
        'show_find': '返回货源核对资料，使用原生选项框让用户确认找到的货。',
        'show_choices': '整理候选数据后，按原顺序显示原生选项框。工具结果不是用户的选择。',
    }.get(tool['name'], tool['description'].replace('展示确认卡片', '用原生选项框确认')) + NATIVE
    return tool
