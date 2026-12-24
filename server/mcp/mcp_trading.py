"""上架与销售 MCP 工具。"""
from server import agent_reads
from server.listing import listing_plan, listing_state
from server.trading import on_sale
from . import mcp_xianyu
from server.listing.listing_agent import listing_candidates, package_preview
from .mcp_files import link
from .mcp_paging import COPY_FIELDS, PAGING, paged
from .mcp_prompts import LISTING_STYLE, XIANYU_BROWSER, XIANYU_PAGE
from .mcp_schemas import BY, COPIES, CURSOR, DAY, LISTING_STATE, MONEY, LISTING_PLAN, ON_SALE, ORDER, ORDERS, PACKAGE, READ, RECEIPT
from .mcp_schemas import BOOL, SHIPPING, VERIFIED_AT, WRITE, obj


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
    svc.operation_refs.package(h.operation_principal, manifest)
    return manifest


def tools(tool):
    return [
        tool('find_listing_copies', '查可上架的副本', 'listing:read',
             '按名称、唱片编号或条码定位国内与海外的库存副本，另给账本上架标记 listed。每页 20 条。' + COPY_FIELDS + PAGING,
             obj({'q': {'type': 'string', 'minLength': 1, 'maxLength': 200}, 'by': BY, 'cursor': CURSOR}, ['q']), COPIES,
             paged('find_listing_copies', 'copies', lambda svc, args: listing_candidates(svc.store, args, identity=True)), READ),
        tool('get_listing_package', '取上架资料', 'listing:read',
             '返回副本关联的 xianyuItemId（可为空，下架可能保留，不代表在线）、发行资料、实物资料、照片顺序 photoOrder（原图序号，首个为首图）和 revision（登记上架回执要用），以及 10 分钟内有效的 ZIP 下载链接'
             '（materials.json + 按顺序编号的原图，不需令牌）。不含成本、渠道和私人备注；品相只以照片和确认过的实物信息为准。'
             '曲目在 facts.release.media 里按碟列出，没有分碟资料时才给 tracklist。可复用符合标准的 salesCopy，needsReview 为真时须重新核对。副本或照片变更后，请重新取资料。调顺序时同时给 order 和当前 photoRevision；photos=false 只要资料。'
             '发行地区优先看 countryOverride。用户要求实际发布闲鱼时，先查阅 record_listing_receipt 的浏览器发布流程。' + LISTING_STYLE,
             obj({'id': {'type': 'string', 'pattern': '^[0-9a-f]{32}$'}, 'photos': {'type': 'boolean', 'default': True},
                  'order': {'type': 'array', 'items': {'type': 'integer', 'minimum': 0}},
                  'photoRevision': {'type': 'integer', 'minimum': 0}}, ['id']), PACKAGE, listing_package, READ),
        tool('prepare_listing', '准备发布', ('listing:read', 'trading:write'),
             '发布闲鱼前一次备齐：可直接填的 description（标题、空行、正文）、存储介质 medium、照片 download 与 photoOrder、price、shipping、location、'
             '库存里的同名副本 sameAlbum（含闲鱼商品号与标价）和缺项 missing。ready=true 只表示 Obi 里资料齐了，仍须核对闲鱼在售列表并取得用户明确授权。'
             '给 price、shipping、location 会存到这张副本，下次直接带出。只填用户说过的值，不代为定价。'
             '用户说以后都这样时，加 saveDefaults=true 把这次给的运费、所在地存为默认。source 为 lastListing 表示沿用上次发布的运费，须向用户说明。'
             '只存在 Obi，不操作闲鱼。' + XIANYU_PAGE,
             obj({'id': {'type': 'string', 'pattern': '^[0-9a-f]{32}$'}, 'price': MONEY, 'shipping': SHIPPING,
                  'location': {'type': 'string', 'minLength': 1, 'maxLength': 40, 'description': '商品页公开显示的所在地，如城市名'},
                  'saveDefaults': BOOL}, ['id']), LISTING_PLAN, listing_plan.prepare, WRITE, lock=True),
        tool('check_on_sale', '核对在售列表', ('listing:read', 'listing:sync'),
             '打开闲鱼在售列表时用，发布前每批一次。把看到的商品一次传来，更新已登记商品的价格，并列出 Obi 没登记的 unregistered。'
             'duplicate=true 表示 Obi 里同名的都已挂在别的商品上，可能重复上架，提醒用户，不代为下架。sameAlbum 按标题匹配，须看实拍确认。标题只写译名或缩写时匹配不到，sameAlbum 为空的唱片也要逐件辨认。'
             '先核实卖家，滚到底，total 填页面上「在售」后面的数字。件数一致才算完整 complete，才给 Obi 标为在架却没看到的 notSeen。'
             'notSeen 和 needsReview 只供复查，不改上架标记，不推断售出。不代替 commit_xianyu_sync 的完整核对。' + mcp_xianyu.PRICE +
             '价格看不清就不填。可原样重试。',
             obj({'sellerVerified': BOOL, 'total': {'type': 'integer', 'minimum': 0}, 'verifiedAt': VERIFIED_AT,
                  'items': {'type': 'array', 'maxItems': 500, 'items': obj(
                      {'itemId': mcp_xianyu.ITEM, 'title': {'type': 'string', 'minLength': 1, 'maxLength': 2000}, 'price': MONEY},
                      ['itemId', 'title'])}}, ['sellerVerified', 'total', 'verifiedAt', 'items']),
             ON_SALE, on_sale.check, WRITE, lock=True),
        tool('record_listing_receipt', '登记上架回执', 'trading:write',
             '闲鱼商品发布后、回读确认在线，再登记：副本标记为已上架并保存商品链接。revision 用 get_listing_package '
             '返回的最新值。运费 mode 为 free、fixed（带 amount）、actual 或 pickup。可原样重试，返回同一结果。' + XIANYU_BROWSER,
             obj({'id': {'type': 'string', 'pattern': '^[0-9a-f]{32}$'}, 'revision': {'type': 'integer'},
                  'itemId': {'type': 'string', 'description': '闲鱼商品号'}, 'status': {'type': 'string', 'enum': ['online']},
                  'price': MONEY, 'shipping': SHIPPING,
                  'verifiedAt': VERIFIED_AT},
                 ['id', 'revision', 'itemId', 'status', 'price', 'shipping', 'verifiedAt']), RECEIPT,
             lambda h, svc, args: svc.store.record_xianyu_listing(args), WRITE, lock=True),
        tool('update_listing_status', '同步商品状态', 'listing:sync',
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
             lambda h, svc, args: svc.store.record_xianyu_order(args), WRITE, lock=True),
        tool('record_settlement', '同步收货与到账', 'trading:write',
             '回报已核实的买家收货（buyerReceived）和实际到账日期（settledDate），可分次、任意顺序；两项齐全后按到账日期'
             '入账为「已交易」。订单还没登记时会冲突：先 record_paid_order 再重试。',
             obj({'orderId': {'type': 'string'}, 'buyerReceived': {'type': 'boolean'},
                  'settledDate': DAY}, ['orderId']), ORDER, lambda h, svc, args: svc.store.record_xianyu_settlement(args), WRITE, lock=True),
        tool('list_open_orders', '列出未完成的闲鱼订单', 'trading:write',
             '对账用：列出「售出中」的闲鱼销售单（按付款日期从早到晚），每单给订单号、付款日、成交价、商品、已知的买家收货与'
             '到账日期，以及 missing（还差哪几项）。核实后用 record_settlement 补齐。',
             obj({}), ORDERS, lambda _h, svc, args: agent_reads.open_orders(svc, args), READ),
    ]
