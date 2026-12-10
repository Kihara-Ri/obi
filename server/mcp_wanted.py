"""MCP 委托工具（reserve:read / reserve:write）的参数、返回格式和调用；业务在 wanted。

choose_wanted_target、show_find 是「渲染工具」：带 _meta.ui.resourceUri，支持 MCP Apps 的客户端（ChatGPT、Claude）
在对话里显示选项卡片，用户点一下由卡片调用 add_wanted / update_wanted_status / draft_purchase；
不支持的客户端拿到同一份数据和编号选项，让用户回一个数字。withdraw_wanted 只给卡片用（visibility: app）。
"""
from domain import ConflictError
from . import wanted
from .mcp_apps import CARD
from .mcp_errors import ToolError, error
from .mcp_schemas import READ, WRITE, obj, out

READ_SCOPE, WRITE_SCOPE = 'reserve:read', 'reserve:write'
S, I, B = {'type': 'string'}, {'type': 'integer'}, {'type': 'boolean'}
REVISION = {'type': 'integer', 'minimum': 0, 'description': '委托清单当前版本：用最近一次读到的 revision'}
ALBUM = obj({'artist': S, 'title': S, 'requirement': {'type': 'string', 'description': '版本要求，如「日版带侧标」'},
             'note': S})
ITEM = out({'id': S, 'artist': S, 'title': S, 'requirement': S, 'status': {'type': 'string', 'enum': ['wanted', 'found', 'delivered']},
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


def show_find(h, svc, args):
    doc = wanted.load(svc.store)
    item = wanted.view(*wanted.find(doc, args.get('itemId')))
    scopes = h.mcp_caller[1]
    can_draft = 'purchase:draft' in scopes and wanted.module_on(svc.store, 'acquisition')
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
        tool('choose_wanted_target', '让用户选这张算谁的', WRITE_SCOPE,
             '要把一张专辑记进委托、但用户没说是谁要的时调用：在对话里弹出选项卡片（委托里已有的同名条目、自己想要、'
             '某位客户的委托、新客户），用户点选后由卡片完成写入，不要替用户选。本身不写入。'
             '客户端不能显示卡片时，把 matches / people 编成编号选项问用户，再按回答调用 add_wanted。',
             ALBUM, out({'view': S, 'album': out({}), 'matches': ITEMS, 'people': {'type': 'array'}, 'revision': I},
                        ['matches', 'people', 'revision']),
             guarded(lambda _h, svc, a: wanted.targets(svc.store, a)), READ, meta=UI()),
        tool('add_wanted', '把专辑记进委托', WRITE_SCOPE,
             'target 必须是用户明确选的：mine / order（personId + orderId）/ new_order（personId）/ new_customer（name，'
             '先和用户确认称呼）。缺 target 时返回 needs_choice 和可选项。同一处已有同名待找的专辑时原样返回，可重试。'
             '一次 1–20 张；revision 用最近读到的值，冲突时返回 stale_revision。',
             obj({'target': TARGET, 'items': {'type': 'array', 'minItems': 1, 'maxItems': 20, 'items': ALBUM},
                  'revision': REVISION}, ['items', 'revision']),
             out({'added': ITEMS, 'existing': ITEMS, 'target': {'type': ['object', 'null']}, 'created': out({}),
                  'revision': I}, ['added', 'existing', 'revision']),
             guarded(lambda h, svc, a: wanted.add(svc.store, a.get('target'), a.get('items'), a.get('revision'),
                                                  getattr(h, 'mcp_actor', None))), WRITE, lock=True),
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
             guarded(lambda _h, svc, a: wanted.set_status(svc.store, a.get('itemId'), a.get('status'), a.get('revision'),
                                                          a.get('recordId'))), WRITE, lock=True),
        tool('withdraw_wanted', '撤销刚加入的专辑', WRITE_SCOPE,
             '卡片上的「撤销」用：删掉刚经 Agent 加入、还在待找的条目，随之空出来的新委托、新客户一起删。',
             obj({'itemIds': {'type': 'array', 'items': S}, 'created': obj({'person': B, 'order': B}),
                  'revision': REVISION}, ['itemIds', 'revision']),
             out({'withdrawn': {'type': 'array'}, 'revision': I}, ['withdrawn', 'revision']),
             guarded(lambda _h, svc, a: wanted.withdraw(svc.store, a.get('itemIds'), a.get('revision'), a.get('created'))),
             {**WRITE, 'destructiveHint': True}, lock=True, meta=UI(['app'])),
    ]

