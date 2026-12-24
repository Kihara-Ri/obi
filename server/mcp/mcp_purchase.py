"""MCP draft_purchase（purchase:draft）的参数、返回格式与调用；业务在 purchase_drafts。"""
from server.purchasing import purchase_drafts
from .mcp_schemas import DAY, obj, out

SCOPE = 'purchase:draft'
DESCRIPTION = ('只写「待确认买入」草稿，不改账本：用户在 Obi 里点开草稿，核对发行版后保存才真正入账，也可丢弃。'
               '用于用户已决定买（或已下单）的唱片。price 是商品标价（JPY 不带小数也可），currency 为 JPY 或 CNY；'
               'url 是商品页链接，同一链接已有待确认草稿时原样返回那一张，可重试。catalogNumber / barcode 帮用户在 Obi '
               '里直接查到发行版。为委托找的货带上 wantedItemId（需 reserve:read 查到），入账时那条自动记为已找到。一次 1–20 张，待确认上限 100 张。')
TEXT = {'type': 'string', 'minLength': 1}
MONEY = {'type': 'string', 'pattern': r'^\d+(\.\d{1,2})?$', 'description': '按 currency 计的金额字符串'}
ITEM = obj({'artist': TEXT, 'title': TEXT, 'currency': {'type': 'string', 'enum': ['JPY', 'CNY'], 'default': 'JPY'},
            'price': MONEY, 'buyPostage': MONEY, 'date': DAY,
            'location': {'type': 'string', 'description': '店铺或网站名'},
            'url': {'type': 'string', 'description': '商品页链接'}, 'catalogNumber': {'type': 'string'},
            'barcode': {'type': 'string'}, 'condition': {'type': 'string', 'description': '品相（卖家描述）'},
            'note': {'type': 'string', 'description': '入选理由或给用户的提醒'},
            'wantedItemId': {'type': 'string', 'description': '为委托里哪一条找的（list_wanted 的 id）：入账时那条自动记为已找到'}},
           ['artist', 'title', 'price'])
INPUT = obj({'items': {'type': 'array', 'minItems': 1, 'maxItems': 20, 'items': ITEM}}, ['items'])
STR = {'type': 'string'}
OUTPUT = out({'drafts': {'type': 'array', 'items': out({'id': STR, 'artist': STR, 'title': STR, 'currency': STR,
                                                         'price': STR, 'url': STR, 'createdAt': STR,
                                                         'wantedFor': STR},
                                                        ['id', 'artist', 'title', 'currency', 'price'])},
              'pending': {'type': 'integer', 'description': '现在待确认的草稿总数'}}, ['drafts', 'pending'])


def draft_purchase(h, svc, args):
    from .mcp_errors import ToolError, error
    items = args.get('items')
    if isinstance(items, list) and any(isinstance(i, dict) and i.get('wantedItemId') for i in items):
        if 'reserve:read' not in h.mcp_caller[1]:
            raise ToolError(error('insufficient_scope', '关联委托需要查委托权限', scope='reserve:read'))
    return purchase_drafts.add(svc.store, args.get('items'), getattr(h, 'mcp_actor', None))
