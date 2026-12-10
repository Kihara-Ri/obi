"""MCP Apps（io.modelcontextprotocol/ui，规范 2026-01-26）：对话里的选项卡片。

渲染工具在 _meta.ui.resourceUri 指向 CARD；客户端用 resources/read 取回一份完整 HTML（mcp_ui/ 下的
card.html 内联 card.css、card.js），在沙箱 iframe 里显示，经 postMessage 的 JSON-RPC 桥调用 Obi 工具。
卡片不加载任何外部资源（默认 CSP 即可），封面不显示。不支持 MCP Apps 的客户端不读这个资源，照常用工具结果。
"""
from functools import lru_cache
from pathlib import Path

from .mcp_protocol import RpcError

CARD = 'ui://obi/wanted-card.html'
MIME = 'text/html;profile=mcp-app'
HERE = Path(__file__).with_name('mcp_ui')
RESOURCE = {'uri': CARD, 'name': 'obi-wanted-card', 'title': '委托选项卡片',
            'description': '选这张专辑算谁的、确认找到的货：点选即写入委托或记待确认买入', 'mimeType': MIME}


@lru_cache(maxsize=1)
def card_html():
    page = (HERE / 'card.html').read_text(encoding='utf-8')
    return (page.replace('/*CARD_CSS*/', (HERE / 'card.css').read_text(encoding='utf-8'))
                .replace('/*CARD_JS*/', (HERE / 'card.js').read_text(encoding='utf-8')))


def list_resources():
    return {'resources': [RESOURCE]}


def read_resource(params):
    if params.get('uri') != CARD:
        raise RpcError(-32002, f"未知资源：{params.get('uri')}")
    return {'contents': [{'uri': CARD, 'mimeType': MIME, 'text': card_html(),
                          '_meta': {'ui': {'prefersBorder': True}}}]}
