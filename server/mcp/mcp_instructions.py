"""连接时发给客户端的总说明（D-051）。

只写跨工具的规则，以及每类任务该先看哪个工具。细则放在对应工具的说明里，这里不拼接整段 GUIDE：
Claude Code 只保留前 2048 个字符，超出部分会被直接截掉。重要的写在前面，长度由 tests/test_mcp_instructions.py 把关。
"""
from .mcp_choices import NATIVE
from .mcp_presentation import GUIDE as PRESENTATION

LIMIT = 1600   # 离 2048 留出余量，给客户端自己加的前后缀

COMMON = (
    'Obi 提供唱片收藏和二手交易的业务工具。按本次任务的目标和范围，自主选择、组合已授权的工具，复用已核实的结果。'
    '场景模板是可选的任务起点。各流程的细则写在工具说明里，首次使用前先读完点名的工具说明。收到截图先由你识别可见文字。\n'
    '【写入】须在本次任务要求的范围内，只提交已核实的事实。结果不明时先回读，交易写入可原样重试。'
    '副本更正使用当前副本版本，遇到版本冲突先核对。有多个副本而证据不足时请用户确认。'
    '结果 approvalRequired 为 true 时，须等本人在 Obi 设置 → 高级 → MCP 服务 → 全部活动 允许本次提交，不得代点或改用别的入口。'
    '金额按指定币种传字符串，日期 YYYY-MM-DD。不要输出密钥、原始参数或私人信息。\n'
    '【汇报】调用前简述来源、对象和目的。' + PRESENTATION + '批量调用合并计数，'
    '失败、拦截、待审批逐项说明。默认不显示回执编号。没有回执就说明结果未确认，不编造。其他来源的结果不称为 MCP 回执。'
    '细则见 get_operation_receipts。完成时交付结果、待确认项及实际写入。'
    '\n'
    '【委托与找货】只认作品，默认不限版本，不问要哪一版。照片、编号和条码仅供识别，不代表版本要求。单纯找货不登记。'
    '登记前先 list_wanted 查重、list_wanted_targets 核对归属，再 resolve_albums、prepare_wanted、add_wanted，细则见 resolve_albums。'
    '缺封面时按 add_wanted 的说明主动补查。到货才调用 search_editions 核版。\n'
    '【上架】用懂音乐和版本的个人卖家口吻，只写已核实的内容。文案规范见 get_listing_package，保存用 save_listing_copy，'
    '实际发布用 prepare_listing 备齐，先读 record_listing_receipt 并取得用户明确授权。只准备资料时，以交付草稿和选图为终点。\n'
    '【闲鱼】只按需同步。要求同步、准备上架或查销售利润时先查 get_xianyu_sync_status，细则在它的说明里。'
    '查国内库存直接看 list_domestic_inventory 自带的 xianyuSync。有活动价就只取活动价。'
    '发布、成交和到账须实时核实，不能依赖缓存。无浏览器或未登录时用账本并说明时效，用户跳过后本会话不重复询问。\n'
)
CARDS = (
    '【让用户选择】优先用点选卡片，展示后停下等实际选择，取消或未选不操作。加入清单但归属不明用 choose_wanted_target，'
    '为委托找到货用 show_find，其他用 show_choices。没有卡片时用客户端原生选择框。不让用户打字，不重复问已明确的事，不替用户选择。')

INSTRUCTIONS = COMMON + CARDS
NATIVE_INSTRUCTIONS = COMMON + '【让用户选择】' + NATIVE   # 用客户端自带选项框的连接（ChatGPT、本机适配器）
