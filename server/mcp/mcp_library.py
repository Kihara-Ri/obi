"""Public MCP contracts for cross-client copy, purchasing and ledger workflows."""
from . import mcp_editions as editions, mcp_ledger_reads as reads, mcp_stock as stock, mcp_upkeep
from .mcp_schemas import READ, WRITE, DAY, obj, out
from .mcp_workflows import COPY_WRITES, handler
from .mcp_choices import UI
from server.inventory.copy_writes import LIMIT as COPY_LIMIT
from .mcp_prompts import LISTING_STYLE
from server.inventory.record_requirements import OBI_CHOICES

S, I, B = {'type':'string'}, {'type':'integer'}, {'type':'boolean'}
MONEY = dict(S, pattern=r'^\d+(\.\d{1,2})?$')
UNIT = dict(S, enum=['CNY','JPY'])
IDS = dict(type='array', items=S)
PAGE = out(dict(items={'type':'array'}, total=I, nextOffset={'type':['integer','null']}), ['items','total','nextOffset'])
PAGING = '每页40条，nextOffset 非空时作为 offset 继续翻页。'
PROOF = dict(type='object', additionalProperties=S, description='除 evidence 自身外，与同层所有字段逐一同名，包括 pendingRelease、manualRelease 和 countryOverride 等已传字段。值为照片位置与原文、用户确认原话或可追溯的目录来源。')
REGION = dict(S, description="使用两位地区代码，如日本 JP、英国 GB、美国 US。")
ALBUM = obj({**dict.fromkeys((editions.COPY+' '+editions.INFO).split(), S),
             'obi':dict(S,enum=list(OBI_CHOICES)), 'country':REGION, 'countryOverride':REGION, 'manufacturedIn':REGION,
             'releaseYear':dict(S,pattern='[0-9]{4}'), 'releaseDate':dict(S,pattern=r'[0-9]{4}(-[0-9]{2}){0,2}'),
             'candidate':S, 'coverCandidate':S, 'manualRelease':dict(S,enum=['1']),
             'pendingRelease':dict(S,enum=['1']), 'evidence':PROOF}, ['evidence'])
LISTING_COPY = dict(id=S, revision=I, title=dict(S,maxLength=120), body=dict(S,maxLength=5000))
PURCHASE = obj(dict(album=ALBUM, currency=UNIT, date=DAY, location=S, price=MONEY, fees=MONEY,
                    buyPostage=MONEY, coupon=MONEY, actual=MONEY, purchaseDraft=S, status=dict(S,enum=['domestic','overseas'])),
               ['album','currency','date','location','price','status'])
SHIP = obj(dict(action=dict(S,enum=['create','update','arrive','undo_arrive','cancel']), ids=IDS, add=IDS, remove=IDS,
                id=S, date=DAY, method=S, cost=MONEY, currency=UNIT, packing=MONEY, packingCurrency=UNIT,
                duty=MONEY,dutyCurrency=UNIT),['action'])
SALE = obj(dict(action=dict(S,enum=['sell','update','receive','refund','undo_refund','return_postage','cancel',
                                 'terms','pay_balance','ship']),ids=IDS,id=S,channel=S,orderId=S,date=DAY,
                prices=dict(type='object',additionalProperties=MONEY),gross=MONEY,currency=UNIT,fees=MONEY,postage=MONEY,
                packing=MONEY,reservation=S,refund=MONEY,returned=B,unshipped=B,returnPostage=MONEY,deposit=MONEY,
                due=dict(DAY,description='约定付尾款的日期'),balancePaid=DAY,awaitingShip=B,shippedDate=DAY,
                buyer=dict(S,minLength=0,description='归属客户ID，空字符串取消归属'),shipWith=IDS),['action'])
STOCK = obj(dict(action=dict(S,enum=[*stock.MOVES,*stock.LISTING]),ids=IDS,channel=dict(S,maxLength=100),
                 urls=dict(type='object',additionalProperties=dict(S,maxLength=2000,minLength=0))),['action','ids'])
BOUGHT = obj(dict(action=dict(S,enum=['edit','discard_draft']),id=S,revision=I,draftId=S,price=MONEY,currency=UNIT,date=DAY,
                  location=S,fees=MONEY,buyPostage=MONEY,coupon=MONEY,actual=MONEY,askPrice=dict(MONEY,minLength=0)),['action'])
EVIDENCE = ('先从实物图读取背标、盘面、侧标、内圈矩阵、编号，交叉查目录并补查缺项，逐字段提供 evidence。'
            '作品年份 releaseYear、本版日期 releaseDate、发行地区 country、制造地 manufacturedIn 分开。'
            '地区用两位代码（如 JP），obi 只用带侧标、无侧标或原无侧标（日版原发行就不带侧标），日版必填，其他地区可省略，普通盒包装用 Jewel Case。制造地须有实物产地字样或确切压片证据。条码、语言、版权年份不能证明首版或制造地。'
            '证据冲突请索取局部照片，未证实字段省略，禁止猜测、占位和清空原值。')
STEPS = ('先仅传 input 预览，核对副本和差异。approvalRequired=true 时须本人在 Obi 设置 → 高级 → MCP 服务 → 全部活动 允许，聊天确认不能代替，禁止代点。为 false 时核对无误即可提交。提交仅传 plan。verified=false 时已写入但核验异常，先回读，不重试。'
         '冲突或超时先查询，不自动重建计划。金额用字符串。')


def tools(tool):
    def read(name, title, scope, description, schema, fn, output=PAGE):
        return tool(name,title,scope,description,schema,output,handler(name,schema,fn),
                    {**READ,'openWorldHint':scope in ('catalog:read','library:write')})

    def write(name,title,scope,description,schema):
        parallel = ('不同副本可并行预览，确认后可并行提交。同一副本须串行，回读最新 revision 再预览。'
                    if name in COPY_WRITES else '禁止并行提交。')
        return tool(name,title,scope,description+STEPS+parallel,obj(dict(input=schema,plan=S)),
                    out(dict(committed=B,approvalRequired=B,verified=B,needsReview=B,revision=I,plan=S,view=S,operation=S,input=schema,preview={'type':'object'},ids=IDS,id=S,total=I,items={'type':'array'}),['committed']),
                    handler(name,schema),{**WRITE,'destructiveHint':True,'openWorldHint':True},meta=UI)

    return [
        read('search_editions','查实体发行版','catalog:read',
             '用于到货核版或核实用户明确指定的版本。普通找盘只查作品，不要求选版。分别按 barcode、catalogNumber 或 artist+title 搜索，比较多个来源，禁止把数字版当实物。'+EVIDENCE,
             obj(dict(barcode=S,catalogNumber=S,artist=S,title=S,medium=dict(S,enum=['cd','vinyl','other','auto']))),
             editions.search,out({'candidates':{'type':'array'},'sources':{'type':'object'}})),
        read('get_edition','查看发行版详情','catalog:read','传 search_editions 返回的 candidate 核对实体版本。',
             obj(dict(candidate=S),['candidate']),editions.details,out(dict(releaseInfo={'type':'object'}))),
        read('search_covers','查找封面','catalog:read','缺图时主动搜索，默认 AUTO，可改用 JP 或 US。看图核对后用 coverCandidate，委托补图另传 coverEvidence。',
             obj(dict(artist=S,title=S,country=dict(S,enum=['AUTO','JP','US'])),['artist','title']),editions.covers,out(dict(candidates={'type':'array'}))),
        read('inspect_copies','核对副本资料','edition:write','按 q 搜索，指定 id 取完整发行资料、历史证据和用户备注 note、noteAlbum。备注是私人信息，只供核对。'+PAGING,
             obj(dict(id=S,q=S,offset=I)),editions.copies),
        write('update_edition','补充实物资料','edition:write',
              '用 inspect_copies 的 id、revision。changes 仅填已核实字段，保存后副本的必填资料须齐全，缺项会逐一列出。绑定发行版用 candidate，封面用 coverCandidate。预览的 before、after 只列有变化的字段，空串表示会清空。'+EVIDENCE,
              obj(dict(id=S,revision=I,changes=ALBUM),['id','revision','changes'])),
        write('save_listing_copy','保存副本上架文案',('copy:write', 'listing:read'),
              '发行地区优先读取 countryOverride。预览前 10 分钟内须用当前连接取同一副本当前版本的 get_listing_package，核实版本和实物后保存公开标题与正文，不含私人信息、成本、未证实品相。'
              f'多份文案一次提交：input 只给 items（1–{COPY_LIMIT} 份，每份含 id、revision、title、body），整批一起成功或都不保存，出错时列全有问题的副本。'
              '预览的 replaces 是会被覆盖的旧标题，与 targets 同序，没有则为 null。'
              '不会发布或标记上架。回执 verified=true 即标题和正文已核对，needsReview 为真须重新核对，两项正常时不必再回读。' + LISTING_STYLE,
              obj(dict(LISTING_COPY,items=dict(type='array',minItems=1,maxItems=COPY_LIMIT,items=obj(LISTING_COPY,list(LISTING_COPY)))))),
        write('record_purchases','批量买入入账','purchase:write',
              '按票逐张录入，先查重。album 需标题艺人、实体介质 format、地区、包装、侧标和 candidate 或手动类型。location 是购买渠道，status 是库存所在地。'
              '待核对用 pendingRelease="1" 与 countryOverride，album.evidence 也须包含 pendingRelease 和 countryOverride 两项依据。缺必填项先用 draft_purchase。为待确认草稿入账时传 purchaseDraft（见 list_purchase_drafts），草稿与关联委托一并处理。'+EVIDENCE,
              obj(dict(items={'type':'array','minItems':1,'maxItems':50,'items':PURCHASE}),['items'])),
        read('list_purchase_drafts','列出待确认买入','purchase:draft','入账用 record_purchases 的 purchaseDraft，丢弃用 manage_purchase。'+PAGING,
             obj(dict(offset=I)),stock.drafts),
        write('manage_purchase','改买入信息或丢弃草稿',('purchase:write', 'ledger:read'),
              'edit 用 inventory_report 的 id、revision，只填要改的字段。金额、币种或日期变了会清空实际支出并按当日汇率重算。askPrice 是对外售价，传空串恢复自动。discard_draft 用 draftId。',BOUGHT),
        write('manage_copies','管理库存与手动上架',('stock:write', 'ledger:read'),
              'ids 取自 inventory_report（回收站用 status=trash）。to_overseas 调回海外，to_domestic 标为国内，各有 undo_ 撤销。delete 移到回收站，restore 恢复。'
              'list 标记上架，edit_listing 改平台 channel 和逐张链接 urls（副本编号对链接，空串清除），unlist 取消上架。只改 Obi 里的标记，不操作平台。闲鱼已核实的商品用 record_listing_receipt。',STOCK),
        read('inventory_report','库存与数据质量','ledger:read',
             'status 按 domestic/overseas/transit 等筛选，minDays 按持有天数筛库存。duplicate 仅为同艺人同名候选。'+PAGING,
             obj(dict(id=S,status=S,q=S,offset=I,minDays=I,issue=dict(S,enum=['duplicate','cost','metadata','cover']))),reads.inventory),
        read('ledger_report','包裹、销售与利润','ledger:read',
             'from/to 含首尾。shipments 按发货日，sales 按售出日，profit 按到账或退款日。整单金额每行重复，'
             '合计只用 item，knownProfit 排除未知利润，汇总跨全部页。'+PAGING,
             obj({'kind':dict(S,enum=['shipments','sales','profit']),'from':DAY,'to':DAY,'id':S,'offset':I,'status':S},['kind']),reads.ledger),
        write('manage_shipment','管理包裹',('shipment:write', 'ledger:read'),
              'create 用 ids、method、date、cost、currency；update 用 id 和变更字段，add/remove 调整成员；arrive 用 id、date；undo_arrive 撤销签收、cancel 取消在途包裹，只用 id。',SHIP),
        write('manage_sale','销售与退款',('sale:write', 'ledger:read'),
              'sell 用 ids、date、channel、currency、gross 或逐张 prices；交付另传 reservation 客户ID。'
              'update 用 id 改费用或逐张价；receive 用 id、date；refund 另传人民币 refund，退货 returned，未发货 unshipped，收货后也能退，两者都不传为仅退款；return_postage 补填寄回运费 returnPostage；undo_refund 撤销退款、cancel 取消未完成交易，只用 id。'
              '还没发货的单 awaitingShip=true，已收部分记 deposit，尾款日 due，归属客户 buyer，sell 与 terms 均可带；terms 用 id 改这些项，'
              '改为已发货时传 awaitingShip=false 与 shippedDate；pay_balance 用 id、date 登记收到尾款；'
              'ship 用销售单 ids、date 登记发货，同一客户可多笔合并，postage 为整包运费；sell 的 shipWith 为一起发出的待发货销售单ID。',SALE),
        *mcp_upkeep.tools(tool, read, write),
    ]
