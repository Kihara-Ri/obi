"""闲鱼按需核对的 MCP 说明、入参和权限。"""
from server.trading import xianyu_snapshot as snapshot, xianyu_sync as sync
from .mcp_schemas import BOOL, INT, MAYBE_STR, MONEY, OBJ, READ, STR, VERIFIED_AT, WRITE, obj, out

PRICE = '有活动价就只取活动价，否则取当前在售价。保留小数，不用原价、划线价或行情价。'
GUIDE = (PRICE +
    '闲鱼只按需同步，不常驻。查国内库存直接用 list_domestic_inventory 自带的 xianyuSync，不重复查状态。只问统计传 summaryOnly=true。用户要求同步、准备上架或查销售利润时先查 get_xianyu_sync_status。'
    '找盘、核版、委托不触发。完整核对15分钟内可复用，明确强制刷新则 prepare_xianyu_sync(force=true)。'
    '先确认客户端有无浏览器或电脑操作能力，无能力不尝试调用。无浏览器或缺权限直接用账本，说明未实时核实和上次完整时间。未登录可登录或跳过，跳过后本会话不重复询问。'
    '有权限但无法同步时也用 prepare 和 commit 记录原因。有能力时按 prepare_xianyu_sync 的清单在浏览器核实，commit_xianyu_sync 只提交授权范围内的事实或失败原因，再回读。'
    '失败不阻断独立任务。发布、成交和到账须实时核实或有可靠凭证，不能依赖缓存。'
)
RULES = (
    '客户端在已登录的闲鱼网页先核实卖家身份，按商品号关联实物，翻完在售列表并核对总数。先核付款再判断下架。'
    '已付款须有订单号、商品号、付款日、实付与已核实费用，按授权用 record_paid_order，收货及到账用 record_settlement。'
    '先完成订单处理再重新准备清单。卖掉了、合并专拍、退款、取消等证据不足时只列异常，不推算收入。'
    '逐件确认，变化需复查详情。' + PRICE + 'online 带实际价格字符串。仅活动价无法核实时用 promotion 且不填价格。offline 仅限明确已下架且列表不在售，'
    '两轮完整列表相隔至少5分钟才取消上架。已删除、列表缺失、审核、冲突分别报 deleted、missing、review、conflict。'
    '未关联的在售唱片用 newItemIds 报告，先核对实拍，禁止自动绑定。'
    '无浏览器 no_browser、未登录 login_required、主动跳过 skipped、账号不符 account_mismatch 仅提交原因。'
    '验证 verification、网络 network、页不全 incomplete 时暂停，可保留已核实的部分，不推断其余。'
    '只读要求或无写权限时不提交。只报本次变化、未核实项和上次完整时间，不上传登录凭据或买家资料。'
)
ITEM = {'type':'string', 'pattern':r'^[0-9]{1,32}$'}
OBS = obj({'id':STR, 'itemId':ITEM, 'status':{'type':'string', 'enum':list(sync.OBSERVED)},
           'price':{**MONEY, 'description':PRICE}, 'verifiedAt':VERIFIED_AT}, ['id','itemId','status'])
COMMIT = obj({'plan':STR, 'reason':{'type':'string','enum':list(sync.REASONS)},
              'sellerVerified':BOOL, 'listComplete':BOOL,
              'observations':{'type':'array', 'items': OBS},
              'newItemIds':{'type':'array','items':ITEM,'maxItems':500}}, ['plan'])
ARRAY = {'type':'array', 'items':OBJ}
RESULT = {'lastCompleteAt':MAYBE_STR, 'lastAttempt':{'type':['object','null']}, 'issues':ARRAY}
STATUS = {**RESULT, 'items':ARRAY, 'total':INT, 'fresh':BOOL, 'reuseSeconds':INT, 'pendingCount':INT}


def tools(tool):
    return [
        tool('get_xianyu_sync_status', '读闲鱼同步状态', ['listing:read', 'inventory:read', 'ledger:read'],
             '读取跨客户端共享的上次完整时间、最近尝试与异常数。库存、账本或上架只读仅见时效。上架读和商品同步齐全时传 details=true 查看逐件标价、时间及异常。' + GUIDE,
             obj({'details':BOOL}), out(STATUS), snapshot.status, READ),
        tool('prepare_xianyu_sync', '准备闲鱼核对清单', snapshot.SYNC_SCOPES,
             '需商品同步权限。不访问闲鱼。action=reuse 复用，check 返回本连接10分钟有效的 plan 和 items。' + RULES,
             obj({'force':BOOL}), out({**STATUS, 'plan':STR, 'expiresIn':INT, 'startedAt':STR, 'action':STR}),
             snapshot.prepare, READ),
        tool('commit_xianyu_sync', '登记闲鱼核对结果', snapshot.SYNC_SCOPES[::-1],
             '需上架资料权限。提交本轮 plan，sellerVerified 表示核实卖家，listComplete 表示已查完整列表。'
             'observations 逐条传清单 id、itemId、status，核实时间默认提交时间。未检查不填。原样重试，冲突先回读。' + RULES,
             COMMIT, out({**RESULT, 'changes':ARRAY}), sync.commit, WRITE, lock=True),
    ]
