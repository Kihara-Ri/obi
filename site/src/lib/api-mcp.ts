// 「接口」页 A 面：MCP 接入、权限、工具与场景模板。
// 与 server/mcp_tools.py（工具名、权限、参数）、server/mcp_prompts.py（模板）、docs/MCP接入.md 同步；改一处要改另一处。
export interface Field { k: string; v: string; need?: boolean }
export interface Tool { name: string; title: string; scope: string; write?: boolean; http: string; does: string; args: Field[]; ret: string }
export interface ToolGroup { id: string; title: string; tools: Tool[] }
export interface Prompt { name: string; title: string; scopes: string; args: string }

export const scopes = [
  { name: 'edition:write', can: '核对实物版本', needs: '' },
  { name: 'copy:write', can: '保存上架文案', needs: '二手交易' },
  { name: 'ledger:read', can: '账本分析', needs: '' },
  { name: 'purchase:write', can: '买入入账', needs: '收藏成本' },
  { name: 'shipment:write', can: '管理包裹', needs: '海外周转' },
  { name: 'sale:write', can: '管理销售', needs: '二手交易' },
  { name: 'customer:write', can: '客户与定金', needs: '二手交易' },
  { name: 'listing:read', can: '查库存、取资料包', needs: '二手交易' },
  { name: 'listing:sync', can: '商品改价和上下架状态', needs: '二手交易' },
  { name: 'trading:write', can: '回执、订单、到账', needs: '二手交易' },
  { name: 'collection:read', can: '已购查询（不含金额）', needs: '' },
  { name: 'collection:list', can: '全库 CD 目录', needs: '' },
  { name: 'inventory:read', can: '国内实物库存、照片计数', needs: '' },
  { name: 'record:correct', can: '更正副本标题和版号', needs: '' },
  { name: 'insight:read', can: '采购评估', needs: '' },
  { name: 'purchase:draft', can: '记待确认买入（不改账本）', needs: '收藏成本' },
  { name: 'reserve:read', can: '查委托（含客户称呼）', needs: '二手交易' },
  { name: 'catalog:read', can: '查公开专辑、艺人作品和版本', needs: '' },
  { name: 'reserve:add', can: '预览和添加作品', needs: '二手交易' },
  { name: 'reserve:edit', can: '提议修改，需本人确认', needs: '二手交易' },
  { name: 'reserve:repair', can: '按旧值清理误填与补缺', needs: '二手交易' },
  { name: 'reserve:write', can: '标记找到、撤回待找或撤销本次新增', needs: '二手交易' },
];

export const issue = 'docker compose exec app python3 -m server.client_admin \\\n  add 上架Agent --scope listing:read --scope trading:write';

export const clients = [
  { id: 'claude', label: 'Claude Code', code: 'claude mcp add --transport http obi https://your.domain/mcp \\\n  --header "Authorization: Bearer obi_client_…"' },
  { id: 'codex', label: 'Codex CLI', code: 'codex mcp add obi --url https://your.domain/mcp \\\n  --bearer-token-env-var OBI_MCP_TOKEN' },
  { id: 'json', label: 'Cursor / VS Code', code: '{"mcpServers": {"obi": {"type": "http",\n  "url": "https://your.domain/mcp",\n  "headers": {"Authorization": "Bearer obi_client_…"}}}}' },
  { id: 'remote', label: '只认本机命令', code: '{"mcpServers": {"obi": {"command": "npx",\n  "args": ["-y", "mcp-remote", "https://your.domain/mcp",\n    "--header", "Authorization:Bearer obi_client_…"]}}}' },
];

const by: Field = { k: 'by', v: 'text · catalogNumber · barcode，默认 text' };
const halfLife: Field = { k: 'halfLifeDays', v: '60–720，默认 180：近期加权的半衰期（天）' };
const id: Field = { k: 'id', v: '副本 id（32 位十六进制）', need: true };
const money = '人民币字符串，最多两位小数';

import { additionalTools } from './api-operations';

export const toolGroups: ToolGroup[] = [
  ...additionalTools,
  { id: 'mcp-library', title: '实物核版与记账', tools: [
      { name: 'get_operation_receipts', title: '核对操作回执', scope: '任一可用业务工具', http: '仅 MCP',
        does: '核对同一连接与授权范围内的操作并按状态汇总。', args: [{ k: 'ids', v: '1–50 个回执编号，不含 #', need: true }], ret: 'receipts、counts、unavailable' },
      { name: 'show_choices', title: '点选答案', scope: '任一可用业务工具', http: '仅 MCP',
        does: '找盘时只点选作品，无需先选版本。其他问题可单选或多选。', args: [{ k: '参数', v: 'albums 或 question、options、multiple' }], ret: 'choiceId、pending' },
      { name: 'search_editions', title: '查实体发行版', scope: 'catalog:read', write: false, http: '仅 MCP',
        does: '分别按 barcode、catalogNumber 或 artist+title 搜索，比较多个来源，禁止把数字版当实物。', args: [{ k: '参数', v: 'barcode、catalogNumber、artist、title、medium' }], ret: 'candidates、sources' },
      { name: 'get_edition', title: '查看发行版详情', scope: 'catalog:read', write: false, http: '仅 MCP',
        does: '传 search_editions 返回的 candidate 核对实体版本。', args: [{ k: '参数', v: 'candidate' }], ret: 'releaseInfo' },
      { name: 'search_covers', title: '查找封面', scope: 'catalog:read', write: false, http: '仅 MCP',
        does: '核对艺人、作品与图片后才使用 coverCandidate。', args: [{ k: '参数', v: 'artist、title' }], ret: 'candidates' },
      { name: 'inspect_copies', title: '核对副本资料', scope: 'edition:write', write: false, http: '仅 MCP',
        does: '按 q 搜索，指定 id 取完整发行资料和历史证据。', args: [{ k: '参数', v: 'id、q、offset' }], ret: 'items、total、nextOffset' },
      { name: 'update_edition', title: '补充实物资料', scope: 'edition:write', write: true, http: '仅 MCP',
        does: '用 inspect_copies 的 id、revision。changes 仅填已核实字段，绑定发行版用 candidate，封面用 coverCandidate。', args: [{ k: 'input 或 plan', v: 'id、revision、changes' }], ret: '预览返回 plan，提交返回 committed' },
      { name: 'save_listing_copy', title: '保存副本上架文案', scope: 'copy:write listing:read', write: true, http: '仅 MCP',
        does: '先取 get_listing_package，发行地区优先读取 countryOverride。仅保存公开标题和正文，定价建议、核版证据和疑点另列。不会发布或标记上架。回读 salesCopy 核对全文，needsReview 为真须重新核对。', args: [{ k: 'input 或 plan', v: 'id、revision、title、body' }], ret: '预览返回 plan，提交返回 committed' },
      { name: 'record_purchases', title: '批量买入入账', scope: 'purchase:write', write: true, http: '仅 MCP',
        does: '按票逐张录入，先查重。album 需标题艺人、实体介质 format、地区、包装、侧标和 candidate 或手动类型。待核对用 pendingRelease=1 与 countryOverride。缺必填项先用 draft_purchase。', args: [{ k: 'input 或 plan', v: 'items' }], ret: '预览返回 plan，提交返回 committed' },
      { name: 'inventory_report', title: '库存与数据质量', scope: 'ledger:read', write: false, http: '仅 MCP',
        does: 'status 按 domestic/overseas/transit 等筛选，minDays 按持有天数筛库存。duplicate 仅为同艺人同名候选。', args: [{ k: '参数', v: 'id、status、q、offset、minDays、issue' }], ret: 'items、total、nextOffset' },
      { name: 'ledger_report', title: '包裹、销售与利润', scope: 'ledger:read', write: false, http: '仅 MCP',
        does: 'from/to 含首尾。shipments 按发货日，sales 按售出日，profit 按到账或退款日。整单金额每行重复，合计只用 item，knownProfit 排除未知利润，汇总跨全部页。', args: [{ k: '参数', v: 'kind、from、to、id、offset、status' }], ret: 'items、total、nextOffset' },
      { name: 'manage_shipment', title: '管理包裹', scope: 'shipment:write ledger:read', write: true, http: '仅 MCP',
        does: 'create 用 ids、method、date、cost、currency；update 用 id 和变更字段，add/remove 调整成员；arrive 用 id、date。', args: [{ k: 'input 或 plan', v: 'action、ids、add、remove、id、date、method、cost、currency、packing、packingCurrency、duty、dutyCurrency' }], ret: '预览返回 plan，提交返回 committed' },
      { name: 'manage_sale', title: '销售与退款', scope: 'sale:write ledger:read', write: true, http: '仅 MCP',
        does: 'sell 用 ids、date、channel、currency、gross 或逐张 prices；交付另传 reservation 客户ID。update 用 id 改费用或逐张价；receive 用 id、date；refund 另传人民币 refund，退货 returned，未发货 unshipped。', args: [{ k: 'input 或 plan', v: 'action、ids、id、channel、orderId、date、prices、gross、currency、fees、postage、packing、reservation、refund、returned、unshipped、returnPostage' }], ret: '预览返回 plan，提交返回 committed' },
      { name: 'customer_orders', title: '客户委托与定金', scope: 'customer:write reserve:read', write: false, http: '仅 MCP',
        does: '按称呼查客户、委托、定金及交付。', args: [{ k: '参数', v: 'q、offset' }], ret: 'items、total、nextOffset' },
      { name: 'manage_customer', title: '新增客户或修改逐张定金', scope: 'customer:write reserve:read', write: true, http: '仅 MCP',
        does: '用 customer_orders 的 revision。新增只给 name；定金用 personId、orderId、itemId、deposit，须用户明确指定。', args: [{ k: 'input 或 plan', v: 'name、revision、personId、orderId、itemId、deposit' }], ret: '预览返回 plan，提交返回 committed' },
  ] },
  {
    id: 'mcp-insight', title: '采购评估',
    tools: [
      { name: 'get_purchase_profile', title: '读采购画像', scope: 'insight:read', http: 'GET /api/insight/profile',
        does: '按需读取采购画像：汇率、按 CD / LP 的国际运费与整批费用、国内运费、平台扣费率、周转天数、近期最赚钱的艺人与厂牌。',
        args: [halfLife], ret: 'asOf · weighting · costModel · turnover · top' },
      { name: 'evaluate_candidates', title: '评估采购候选', scope: 'insight:read', http: 'POST /api/insight/evaluate',
        does: '一次 1–50 条网站候选：是否已有、同版本或同专辑的历史成本与净收入、落地成本与预计利润。Obi 不保存候选。',
        args: [
          { k: 'candidates', v: '1–50 条：ref（必填，结果按它对应）、catalogNumber、barcode、artist、title、format、price、currency（JPY · CNY）、shippingToWarehouse', need: true },
          halfLife,
        ], ret: 'asOf · weighting · results[]；没卖过时预计利润为 null' },
      { name: 'draft_purchase', title: '记待确认买入', scope: 'purchase:draft', http: '无（仅 MCP）',
        does: '把决定买下的唱片记成草稿，出现在库存页「待确认买入」，由你核对后入账或丢弃；Agent 不直接改账本。同一商品链接重试返回原草稿。',
        args: [
          { k: 'items', v: '1–20 张：artist、title、price（必填，按 currency 计，JPY · CNY）、buyPostage、date、location、url、catalogNumber、barcode、condition、note', need: true },
          { k: 'items[].wantedItemId', v: '为委托里哪条找的：入账时那条自动标记已找到' },
        ], ret: 'drafts[] · pending（待确认总数）' },
      { name: 'resolve_albums', title: '匹配目录作品', scope: 'catalog:read', http: '仅 MCP',
        does: '同艺人合并查询。歧义由你选择，图片信息只供识别。', args: [{ k: 'items', v: '艺人与标题', need: true }], ret: 'results[]' },
      { name: 'choose_wanted_target', title: '让你选这张算谁的', scope: 'reserve:read catalog:read reserve:add', http: '仅 MCP',
        does: '选择自己、客户某次委托或新委托。卡片先预览再提交。', args: [{ k: 'candidate', v: '目录候选引用', need: true }], ret: 'matches[] · people[] · revision' },
      { name: 'prepare_wanted', title: '预览新增', scope: 'reserve:read catalog:read reserve:add', http: '仅 MCP',
        does: '核对清单版本与归属，返回短期计划。', args: [{ k: 'candidates / target / revision', v: '已选作品、归属与版本', need: true }], ret: 'plan · adding · existing' },
      { name: 'add_wanted', title: '添加委托专辑', scope: 'reserve:read catalog:read reserve:add', http: '仅 MCP', write: true,
        does: '要求和备注留空，定金未定。', args: [{ k: 'plan', v: '预览返回的计划', need: true }], ret: 'added · existing · revision' },
      { name: 'show_find', title: '让你确认找到的货', scope: 'reserve:write', http: '无（仅 MCP）',
        does: '卡片列出标价、店铺、品相和链接，你点「记一笔待确认买入」或「只标记已找到」。',
        args: [
          { k: 'itemId', v: 'list_wanted 返回的条目 id', need: true },
          { k: 'find', v: 'price、currency、location、url、condition、catalogNumber、barcode、note' },
        ], ret: 'item · canDraft · revision' },
    ],
  },
  {
    id: 'mcp-purchases', title: '买前查重复',
    tools: [
      { name: 'find_purchases', title: '查已购唱片', scope: 'collection:read', http: 'GET /api/collection/purchases',
        does: '按艺人 / 专辑名、唱片编号或条码查有买入依据的副本。held、in_transit 说明已有。不含金额，每页 20 条。',
        args: [{ k: 'q', v: '1–200 字', need: true }, by, { k: 'status', v: 'held · in_transit · sale_pending · resold · removed' }, { k: 'offset', v: '分页位置' }],
        ret: 'copies[] · nextOffset' },
    ],
  },
  {
    id: 'mcp-correction', title: '更正副本资料',
    tools: [
      { name: 'correct_record_metadata', title: '更正副本标题和版号', scope: 'record:correct', write: true,
        http: '网页 POST /api/records/correction（登录会话）',
        does: '纠正一件实物的标题或唱片编号，保留发行版关联、照片、库存与交易状态。独立 OAuth 授权。',
        args: [{ k: 'id', v: '副本 id', need: true }, { k: 'revision', v: '副本当前版本', need: true },
          { k: 'title', v: '专辑名，与 catalogNumber 至少提供一项' },
          { k: 'catalogNumber', v: '唱片编号，空字符串清除' }],
        ret: 'id · revision · changed · 实际更正字段' },
    ],
  },
  {
    id: 'mcp-listing', title: '闲鱼上架到入账',
    tools: [
      { name: 'get_xianyu_sync_status', title: '读闲鱼同步状态', scope: 'listing:read / inventory:read / ledger:read', http: '仅 MCP',
        does: '查询上次完整核对时间与最近结果。逐项资料需要同时有上架资料和商品同步权限。', args: [{ k: 'details', v: '是否查看明细' }], ret: 'lastCompleteAt · lastAttempt · fresh' },
      { name: 'prepare_xianyu_sync', title: '准备闲鱼核对清单', scope: 'listing:read listing:sync', http: '仅 MCP',
        does: '15 分钟内可复用完整结果，客户端按需核对。', args: [{ k: 'force', v: '强制刷新' }], ret: 'action · plan · items' },
      { name: 'commit_xianyu_sync', title: '登记闲鱼核对结果', scope: 'listing:read listing:sync', write: true, http: '仅 MCP',
        does: '仅提交核实的商品状态或失败原因。', args: [{ k: 'plan', v: '核对计划', need: true }, { k: '观察', v: 'sellerVerified、listComplete、observations、newItemIds、reason' }], ret: 'lastAttempt · changes · issues' },
      { name: 'list_domestic_inventory', title: '列出国内实物库存', scope: 'inventory:read', http: 'GET /api/inventory/domestic',
        does: '每页 200 件，附上架、照片统计和闲鱼同步时效。',
        args: [{ k: 'cursor', v: '上一页的 nextCursor' }, { k: 'summaryOnly', v: '只取统计和同步时效，不翻页' }],
        ret: 'copies[] · total · unlistedCopies · withPhotos · unlistedWithPhotos · xianyuSync · nextCursor' },
      { name: 'find_listing_copies', title: '查可上架的副本', scope: 'listing:read', http: 'GET /api/listing/agent/package?q=…',
        does: '按名称、唱片编号或条码定位国内、海外库存副本。每页 20 条。',
        args: [{ k: 'q', v: '1–200 字', need: true }, by, { k: 'offset', v: '分页位置' }],
        ret: 'copies[]（id、版本、条码、账本上架标记）· nextOffset' },
      { name: 'get_listing_package', title: '取上架资料', scope: 'listing:read', http: 'GET /api/listing/agent/package?id=…',
        does: '发行与实物资料、照片顺序和 revision，另给 10 分钟有效的 ZIP 链接（不需令牌）。不含成本、渠道和私人备注。按个人卖家口吻介绍作品与版本价值，核实日版侧标、附件和品相，不复述照片。',
        args: [id, { k: 'photos', v: 'false 只要资料，默认 true' }, { k: 'order', v: '照片序号数组，需同时给 photoRevision' }, { k: 'photoRevision', v: '当前照片版本' }],
        ret: '清单 · download.url · expiresAt' },
      { name: 'record_listing_receipt', title: '登记上架回执', scope: 'trading:write', write: true, http: 'POST /api/listing/agent/receipts',
        does: '商品发布并回读确认在线后登记：副本标为已上架，存下商品链接。可原样重试。',
        args: [id, { k: 'revision', v: 'get_listing_package 的最新值', need: true }, { k: 'itemId', v: '闲鱼商品号', need: true }, { k: 'status', v: 'online', need: true },
          { k: 'price', v: money, need: true }, { k: 'shipping', v: 'mode：free · fixed（带 amount）· actual · pickup', need: true }, { k: 'verifiedAt', v: '回读确认的时间，带时区', need: true }],
        ret: '回执 · revision · url · listed' },
      { name: 'record_paid_order', title: '登记已付款订单', scope: 'trading:write', write: true, http: 'POST /api/trading/agent/orders',
        does: '买家付款后，以闲鱼订单号为键建立「售出中」销售单。同号同内容可重试。',
        args: [{ k: 'orderId', v: '闲鱼订单号', need: true }, { k: 'itemId', v: '闲鱼商品号', need: true }, { k: 'date', v: 'YYYY-MM-DD', need: true },
          { k: 'gross', v: `实际成交价，${money}`, need: true }, { k: 'fees', v: '平台扣费' }, { k: 'postage', v: '卖家付的寄出运费，省略为 0' }],
        ret: 'saleId · orderId · status · buyerReceived · settledDate' },
      { name: 'record_settlement', title: '同步收货与到账', scope: 'trading:write', write: true, http: 'POST /api/trading/agent/settlements',
        does: '回报核实过的收货与到账，可分次、任意顺序；两项齐全后按到账日期入账为「已交易」。订单未登记时冲突。',
        args: [{ k: 'orderId', v: '闲鱼订单号', need: true }, { k: 'buyerReceived', v: 'true' }, { k: 'settledDate', v: 'YYYY-MM-DD' }],
        ret: '同上：status 为 complete 即已交易' },
    ],
  },
];

export const prompts: Prompt[] = [
  { name: 'xianyu_sync', title: '按需同步闲鱼', scopes: 'listing:read + listing:sync', args: '无参数，按客户端能力核对' },
  { name: 'xianyu_listing', title: '闲鱼上架到入账', scopes: 'listing:read + trading:write', args: 'record：单件或批量副本、价格和运费。授权浏览器发布后逐件核实并登记' },
  { name: 'check_before_buying', title: '买前查重复', scopes: 'collection:read', args: 'record：一张或多张' },
  { name: 'purchase_scouting', title: '采购时挑出值得买的', scopes: 'insight:read', args: 'source：网站或页面 · budget（可选）' },
  { name: 'domestic_stocktake', title: '国内盘点', scopes: 'inventory:read', args: 'focus（可选）：没上架的、缺照片的…' },
  { name: 'batch_correction', title: '批量校对标题和版号', scopes: 'record:correct', args: 'targets：清单、搜索词或规则' },
];

export const protocol = [
  { k: '传输', v: '无状态 Streamable HTTP，只回 application/json；GET /mcp 返回 405，不开 SSE。' },
  { k: '版本', v: '2026-07-28（server/discover）；旧客户端经 initialize 协商 2025-11-25、2025-06-18、2025-03-26。' },
  { k: '方法', v: 'ping · tools/list · tools/call · prompts/list · prompts/get；只列令牌权限内的工具与模板。' },
  { k: '出错', v: '工具失败回 isError 与 structuredContent {code, message, retryable, hint}；conflict、stale_revision 先停下核对，retryable 为真才原样重试。' },
  { k: '鉴权', v: 'OAuth 通过 401 发现元数据，权限不足通过 403 提出新增 scope；兼容手工令牌。' },
];
