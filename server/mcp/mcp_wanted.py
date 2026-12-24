"""MCP 委托工具。专辑选择、计划及修复契约见 mcp_wanted_flow。

choose_wanted_target、show_find 是「渲染工具」：带 _meta.ui.resourceUri，支持 MCP Apps 的客户端（ChatGPT、Claude）
在对话里显示选项卡片，用户点一下由卡片调用 prepare_wanted → add_wanted / update_wanted_status / draft_purchase；
不支持卡片的客户端使用原生选项框。withdraw_wanted 只给卡片用（visibility: app）。
"""
from domain import ConflictError
from server.reservations import wanted
from . import mcp_wanted_flow as flow
from server.mcp_apps import CARD
from .mcp_errors import ToolError, error
from .mcp_schemas import READ, WRITE, obj, out
from server.operations.operation_refs import fields

READ_SCOPE, WRITE_SCOPE = 'reserve:read', 'reserve:write'
S, I, B = {'type': 'string'}, {'type': 'integer'}, {'type': 'boolean'}
REVISION = {'type': 'integer', 'minimum': 0, 'description': '委托清单当前版本：用最近一次读到的 revision'}
ITEM = out({**{k: {'type': ['string', 'null']} for k in ('albumId', 'source', 'year', 'cover', 'note')}, 'id': S, 'artist': S, 'title': S, 'requirement': S, 'status': {'type': 'string', 'enum': ['wanted', 'found', 'delivered']},
            'owner': out({'kind': {'type': 'string', 'enum': ['mine', 'customer']}, 'personId': S, 'name': S},
                         ['kind', 'personId', 'name']),
            'orderId': S, 'recordId': {'type': ['string', 'null']}, 'via': {'type': ['string', 'null']}},
           ['id', 'artist', 'title', 'status', 'owner', 'orderId'])
ITEMS = {'type': 'array', 'items': ITEM}
TARGET = obj({'kind': {'type': 'string', 'enum': ['mine', 'order', 'new_order', 'new_customer'],
                       'description': 'mine 自己想要；order 加到某位客户已有的委托（personId + orderId）；'
                                      'new_order 给已有客户开一次新委托（personId）；new_customer 新客户（name）'},
              'personId': S, 'orderId': S, 'name': S}, ['kind'])
FIND = obj({'price': S, 'currency': {'type': 'string', 'enum': ['JPY', 'CNY']}, 'location': S, 'url': S,
            'condition': S, 'catalogNumber': S, 'barcode': S, 'note': S})
UI = lambda visibility=None: {'ui': {'resourceUri': CARD, **({'visibility': visibility} if visibility else {})}}


def guarded(run):
    def call(h, svc, args):
        try:
            return run(h, svc, args)
        except wanted.NeedsChoice as e:
            raise ToolError(e.data) from None
        except ConflictError as e:
            current = wanted.load(svc.store)['revision']
            raise ToolError(error('stale_revision', str(e), current={'revision': current})) from None
    return call


def status(h, svc, args):
    fields(args, ['itemId', 'status', 'revision'], ['recordId'])
    return wanted.set_status(svc.store, args['itemId'], args['status'], args['revision'], args.get('recordId'))


def show_find(h, svc, args):
    fields(args, ['itemId'], ['find'])
    if 'find' in args: fields(args['find'], [], FIND['properties'])
    doc = wanted.load(svc.store)
    item = wanted.view(*wanted.find(doc, args.get('itemId')))
    scopes = h.mcp_caller[1]
    can_draft = {'purchase:draft', 'reserve:read'} <= scopes and wanted.module_on(svc.store, 'acquisition')
    return {'view': 'find', 'item': item, 'find': args.get('find') or {}, 'canDraft': can_draft, 'revision': doc['revision']}


def tools(tool):
    return [
        tool('list_wanted', '查委托里在找的专辑', READ_SCOPE,
             '查「我自己想要的」和客户委托里的专辑。q 按艺人、专辑名或版本要求搜；status 默认 wanted（待找），'
             'found 已找到、open 未交付、all 全部。每条写明 owner（mine 自己 / customer 客户名）和所在委托。'
             '用户说「帮我找某张」时先查这里，看是谁要的。返回的 revision 供写入时使用。',
             obj({'q': S, 'status': {'type': 'string', 'enum': ['wanted', 'found', 'open', 'all'], 'default': 'wanted'}}),
             out({'items': ITEMS, 'total': I, 'revision': I}, ['items', 'total', 'revision']),
             lambda _h, svc, a: wanted.listing(svc.store, a.get('q') or '', a.get('status') or 'wanted'), READ),
        *flow.tools(tool, guarded, TARGET, UI, ITEMS),
        tool('show_find', '让用户确认找到的货', WRITE_SCOPE,
             '为委托里的一条找到了货时调用：弹出确认卡片，用户点「标记已找到」「记一笔待确认买入」（连接有 purchase:draft '
             '时）或两个都做。本身不写入。find 里放商品信息（标价、币种、店铺、链接、品相、唱片编号）。'
             '客户端不能显示卡片时，问用户要做哪一项，再调用 update_wanted_status / draft_purchase（带 wantedItemId）。',
             obj({'itemId': S, 'find': FIND}, ['itemId']),
             out({'view': S, 'item': ITEM, 'find': out({}), 'canDraft': B, 'revision': I}, ['item', 'canDraft', 'revision']),
             guarded(show_find), READ, meta=UI()),
        tool('update_wanted_status', '改委托条目的状态', WRITE_SCOPE,
             'status=found 标记已找到（recordId 可选：关联库里已有的那一张）；status=wanted 撤回待找。'
             '已是目标状态时原样返回，可重试。交付、定金不在这里，需要用户在 Obi 里操作。',
             obj({'itemId': S, 'status': {'type': 'string', 'enum': ['found', 'wanted']}, 'recordId': S,
                  'revision': REVISION}, ['itemId', 'status', 'revision']),
             out({'item': ITEM, 'revision': I}, ['item', 'revision']),
             guarded(status), WRITE, lock=True),
    ]
