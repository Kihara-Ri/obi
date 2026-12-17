"""MCP 工具表（D-051）：工具复用对应的业务操作，旧接口通过 Capture 适配响应。

工具按权限归组；tools/list 只列出令牌拥有的权限下的工具。参数校验仍由原处理函数负责，
这里的 JSON Schema 只是给 Agent 的说明。
"""
from urllib.parse import urlencode

from domain import ConflictError
from . import agent_reads, mcp_xianyu, listing_state, mcp_library, mcp_choices
from .collection_api import api_purchased_copies
from .cd_catalog import api_cd_catalog
from .domestic_inventory import PATH as INVENTORY_PATH, SCOPE as INVENTORY_SCOPE, api_domestic_inventory
from .insight_api import api_insight_evaluate, api_insight_profile
from .listing_agent import api_agent_package, package_preview
from .mcp_errors import ToolError, error
from .mcp_files import link
from .mcp_prompts import LISTING_STYLE, XIANYU_BROWSER
from .mcp_paging import paged
from . import mcp_purchase as purchase, mcp_wanted
from .mcp_schemas import (ALBUMS, BY, CANDIDATE, COPIES, CORRECTED, CURSOR, DAY, EVALUATION, HALF_LIFE, INVENTORY,
                          LISTING_STATE, MONEY, ORDER, ORDERS, PACKAGE, PROFILE, READ, RECEIPT, VERIFIED_AT, WRITE, obj)
from .oauth_protocol import CORRECTION_SCOPE
from .trading_agent import api_listing_receipt, api_order_settlement, api_paid_order


class Capture:
    """把原处理函数的 h.send 接住，供工具返回。"""

    def __init__(self, path, headers):
        self.path, self.headers, self.status, self.data = path, headers, None, None

    def send(self, data, status=200, **_):
        self.status, self.data = status, data


def get(fn, path):
    def run(h, svc, args):
        params = {k: (','.join(map(str, v)) if isinstance(v, list) else str(v)) for k, v in args.items() if v is not None}
        call = Capture(path + '?' + urlencode(params), h.headers)
        fn(call, svc)
        return call
    return run


def post(fn):
    def run(h, svc, args):
        call = Capture(h.path, h.headers)
        fn(call, svc, args)
        return call
    return run


def listing_package(h, svc, args):
    params = {'id': args.get('id')}
    if args.get('photos') is False:
        params['photos'] = '0'
    if args.get('order') is not None:
        params['order'] = ','.join(map(str, args['order']))
    if args.get('photoRevision') is not None:
        params['photoRevision'] = str(args['photoRevision'])
    manifest = package_preview(svc.store, params)
    manifest['download'] = link(h, svc, manifest)
    call = Capture(h.path, h.headers)
    call.send(manifest)
    return call




def correct_record_metadata(_h, svc, args):
    try:
        saved, _ = svc.store.correct_record_metadata(args)
    except ConflictError as e:
        current = agent_reads.current_copy(svc, args.get('id')) if isinstance(args.get('id'), str) else None
        if current is None:
            raise
        raise ToolError(error('stale_revision', f'冲突：{e}', current=current)) from None
    return saved


def tool(name, title, scope, description, schema, output, run, hints, lock=False, meta=None):
    return {'name': name, 'title': title, 'scope': scope, 'description': description, 'inputSchema': schema,
            'outputSchema': output, 'annotations': {'title': title, **hints}, 'run': run, 'lock': lock,
            **({'_meta': meta} if meta else {})}


PAGING = '翻页：结果带 total 和 nextCursor，把 nextCursor 作为 cursor 传回取下一页，null 表示没有了。'
COPY_FIELDS = '每条副本都有 id、revision、status（held/in_transit/sale_pending/resold/removed）、location、catalogNumber、barcode、label（运输批次编号，如 261209-07；没有为 null）。'



TOOLS = [
    tool('get_purchase_profile', '读采购画像', 'insight:read',
         '读取采购评估所需的汇总：当前与实付日元汇率、按 CD/LP 的每张国际运费与整批费用、国内寄出运费、平台扣费率、'
         '周转天数、近期最赚钱的艺人与厂牌。统计按日期近期加权，只给汇总。',
         obj({'halfLifeDays': HALF_LIFE}), PROFILE, get(api_insight_profile, '/api/insight/profile'), READ),
    tool('evaluate_candidates', '评估采购候选', 'insight:read',
         '把唱片网站上的 1–50 条候选交给 Obi：是否已有（在库/在途）、同版本或同专辑的历史成本与净收入、'
         '落地成本拆分与预计利润。尽量给唱片编号或条码、介质和标价。只有 1 条样本时金额为区间；'
         '没卖过时预计利润为 null，请用外部行情补。Obi 不保存候选。',
         obj({'candidates': {'type': 'array', 'minItems': 1, 'maxItems': 50, 'items': CANDIDATE},
              'halfLifeDays': HALF_LIFE}, ['candidates']), EVALUATION, post(api_insight_evaluate), READ),
    tool('list_cd_albums', '读取全库 CD 目录', 'collection:list',
         '按艺人、专辑名排序列出未移入回收站的 CD 专辑及其作品编号、名称、版次识别码与副本数，含无买价及已售唱片。'
         '每页 200 张；totalCopies 是全库副本数。' + PAGING,
         obj({'cursor': CURSOR}), ALBUMS,
         paged('list_cd_albums', 'albums', get(api_cd_catalog, '/api/collection/cd-albums'), page=200, copies=False), READ),
    tool('list_domestic_inventory', '列出国内实物库存', INVENTORY_SCOPE,
         '按副本分页读取国内实物、发行编号、格式、照片数量及 Obi 上架标记。上架标记来自账本，先看 get_xianyu_sync_status，无法同步时说明时效并继续。'
         '每页 50 件，另给未上架数；原图需另有上架资料权限。' + COPY_FIELDS + PAGING,
         obj({'cursor': CURSOR}), INVENTORY,
         paged('list_domestic_inventory', 'copies', get(api_domestic_inventory, INVENTORY_PATH)), READ),
    tool('find_copies', '查副本当前资料', CORRECTION_SCOPE,
         '更正前定位副本：按 id，或按艺人/专辑名、唱片编号、条码查，返回 id、revision、当前专辑名与唱片编号、条码、介质和'
         '状态。含回收站里的副本（排在最后）。不含金额。每页 20 条。' + COPY_FIELDS + PAGING,
         obj({'id': {'type': 'string', 'minLength': 1}, 'q': {'type': 'string', 'minLength': 1, 'maxLength': 200},
              'by': BY, 'cursor': CURSOR}), COPIES,
         paged('find_copies', 'copies', lambda _h, svc, args: agent_reads.find_copies(svc, args)), READ),
    tool('correct_record_metadata', '更正副本标题和版号', CORRECTION_SCOPE,
         '仅更正一件已确认的实物副本，保留原发行版关联、其他资料、照片与库存、上架及交易状态。'
         '用该副本的当前 id 与 revision，title 和 catalogNumber 至少提供一项；空 catalogNumber 清除编号。'
         '先用 find_copies 取 id 与 revision。版本已变时返回 code=stale_revision 和副本现状（current），核对后用新 revision 重试。',
         obj({'id': {'type': 'string', 'minLength': 1}, 'revision': {'type': 'integer', 'minimum': 1},
              'title': {'type': 'string', 'minLength': 1, 'maxLength': 500},
              'catalogNumber': {'type': 'string', 'maxLength': 5000}}, ['id', 'revision']), CORRECTED,
         correct_record_metadata, {**WRITE, 'idempotentHint': False}, lock=True),
    tool('find_purchases', '查已购唱片', 'collection:read',
         '买之前查是否已经有：按艺人/专辑名、唱片编号或条码查有买入依据的副本。status 为 held（在库）或 '
         'in_transit（在途）说明已有；sale_pending、resold、removed 是买过但已卖出或移除。不含金额。每页 20 条。'
         + COPY_FIELDS + PAGING,
         obj({'q': {'type': 'string', 'minLength': 1, 'maxLength': 200}, 'by': BY,
              'status': {'type': 'string', 'enum': ['held', 'in_transit', 'sale_pending', 'resold', 'removed']},
              'cursor': CURSOR}, ['q']), COPIES,
         paged('find_purchases', 'copies', get(api_purchased_copies, '/api/collection/purchases')), READ),
    tool('find_listing_copies', '查可上架的副本', 'listing:read',
         '按名称、唱片编号或条码定位国内与海外的库存副本，另给账本上架标记 listed。每页 20 条。' + COPY_FIELDS + PAGING,
         obj({'q': {'type': 'string', 'minLength': 1, 'maxLength': 200}, 'by': BY, 'cursor': CURSOR}, ['q']), COPIES,
         paged('find_listing_copies', 'copies', get(api_agent_package, '/api/listing/agent/package')), READ),
    tool('get_listing_package', '取上架资料', 'listing:read',
         '返回副本关联的 xianyuItemId（可为空，下架可能保留，不代表在线）、发行资料、实物资料、照片顺序和 revision（登记上架回执要用），以及 10 分钟内有效的 ZIP 下载链接'
         '（materials.json + 按顺序编号的原图，不需令牌）。不含成本、渠道和私人备注；品相只以照片和确认过的实物信息为准。'
         '可复用符合标准的 salesCopy，needsReview 为真时须重新核对。副本或照片变更后，请重新取资料。调顺序时同时给 order 和当前 photoRevision；photos=false 只要资料。'
         '发行地区优先看 countryOverride。用户要求实际发布闲鱼时，先查阅 record_listing_receipt 的浏览器发布流程。' + LISTING_STYLE,
         obj({'id': {'type': 'string', 'pattern': '^[0-9a-f]{32}$'}, 'photos': {'type': 'boolean', 'default': True},
              'order': {'type': 'array', 'items': {'type': 'integer', 'minimum': 0}},
              'photoRevision': {'type': 'integer', 'minimum': 0}}, ['id']), PACKAGE, listing_package, READ),
    tool('record_listing_receipt', '登记上架回执', 'trading:write',
         '闲鱼商品发布后、回读确认在线，再登记：副本标记为已上架并保存商品链接。revision 用 get_listing_package '
         '返回的最新值。运费 mode 为 free、fixed（带 amount）、actual 或 pickup。可原样重试，返回同一结果。' + XIANYU_BROWSER,
         obj({'id': {'type': 'string', 'pattern': '^[0-9a-f]{32}$'}, 'revision': {'type': 'integer'},
              'itemId': {'type': 'string', 'description': '闲鱼商品号'}, 'status': {'type': 'string', 'enum': ['online']},
              'price': MONEY, 'shipping': obj({'mode': {'type': 'string', 'enum': ['free', 'fixed', 'actual', 'pickup']},
                                               'amount': MONEY}, ['mode']),
              'verifiedAt': VERIFIED_AT},
             ['id', 'revision', 'itemId', 'status', 'price', 'shipping', 'verifiedAt']), RECEIPT,
         post(api_listing_receipt), WRITE, lock=True),
    tool('update_listing_status', '同步商品状态', 'trading:write',
         '已登记回执的闲鱼商品之后改价、下架或重新上架时，回读确认后同步：status=offline 去掉 Obi 上架标记（保留链接）；'
         '' + mcp_xianyu.PRICE + 'online 带 price 记改价，原本已下架则重新标为上架。revision 用副本当前值（find_listing_copies 或 '
         'get_listing_package）。不给 price 时沿用上次价格。可原样重试。',
         obj({'id': {'type': 'string', 'pattern': '^[0-9a-f]{32}$'}, 'revision': {'type': 'integer'},
              'itemId': {'type': 'string', 'description': '闲鱼商品号'},
              'status': {'type': 'string', 'enum': ['online', 'offline']}, 'price': MONEY, 'verifiedAt': VERIFIED_AT},
             ['id', 'revision', 'itemId', 'status', 'verifiedAt']), LISTING_STATE,
         lambda _h, svc, args: listing_state.update_listing_status(svc.store, args), WRITE, lock=True),
    tool('record_paid_order', '登记已付款订单', 'trading:write',
         '买家付款后登记：以闲鱼订单号为键建立「售出中」销售单。gross 是实际成交价，fees 平台扣费，postage 卖家付的'
         '寄出运费（省略为 0）。同号同内容可重试。',
         obj({'orderId': {'type': 'string'}, 'itemId': {'type': 'string'}, 'date': DAY,
              'gross': MONEY, 'fees': MONEY, 'postage': MONEY}, ['orderId', 'itemId', 'date', 'gross']), ORDER,
         post(api_paid_order), WRITE, lock=True),
    tool('record_settlement', '同步收货与到账', 'trading:write',
         '回报已核实的买家收货（buyerReceived）和实际到账日期（settledDate），可分次、任意顺序；两项齐全后按到账日期'
         '入账为「已交易」。订单还没登记时会冲突：先 record_paid_order 再重试。',
         obj({'orderId': {'type': 'string'}, 'buyerReceived': {'type': 'boolean'},
              'settledDate': DAY}, ['orderId']), ORDER, post(api_order_settlement), WRITE, lock=True),
    tool('list_open_orders', '列出未完成的闲鱼订单', 'trading:write',
         '对账用：列出「售出中」的闲鱼销售单（按付款日期从早到晚），每单给订单号、付款日、成交价、商品、已知的买家收货与'
         '到账日期，以及 missing（还差哪几项）。核实后用 record_settlement 补齐。',
         obj({}), ORDERS, lambda _h, svc, args: agent_reads.open_orders(svc, args), READ),
    tool('draft_purchase', '记一笔待确认买入', purchase.SCOPE, purchase.DESCRIPTION, purchase.INPUT, purchase.OUTPUT,
         purchase.draft_purchase, {**WRITE, 'idempotentHint': True}, lock=True),
    *mcp_wanted.tools(tool),
    *mcp_xianyu.tools(tool),
    *mcp_library.tools(tool),
    mcp_choices.register(tool),
]
BY_NAME = {t['name']: t for t in TOOLS}


def visible(scopes):
    return [t for t in TOOLS if not mcp_wanted.flow.missing(t, scopes)]


def describe(t, *, native=False):
    result = {k: t[k] for k in ('name', 'title', 'description', 'inputSchema', 'outputSchema', 'annotations', '_meta') if k in t}
    if native and '_meta' in result:
        from .mcp_apps import native_tool
        return native_tool(result)
    return result
