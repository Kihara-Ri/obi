"""MCP 提示模板（D-051）：声明常见场景的目标、交付与业务边界，由 Agent 选择工具。

模板只按令牌权限列出；内容改动时同步场景指南与站点 site/src/lib/api-mcp.ts。
"""
from domain import ValidationError
from .mcp_xianyu import GUIDE, RULES

LISTING_STYLE = (
    '上架文案用懂音乐和版本的个人卖家口吻，每句话都要帮买家了解作品或判断这张实物。'
    '标题写艺人、专辑、介质和最有辨识度的版本信息。正文一项一行，厂牌、编号、制造地、规格、收录、包装、附件、侧标、品相各自换行，只写已核实的项目。简述音乐或作品背景，用具体差异说明收藏价值，'
    '如曲目、混音、母带、压片、特殊包装或特典。普通版如实写，不炒作稀缺。'
    '动笔前先用 inspect_copies 按 id 看 note 和 noteAlbum，没有该工具则跳过。备注只作核版和品相线索，与实物或目录冲突时请用户确认，不引用原文，不公开进价、来源等私人信息。'
    '逐件核对实拍和发行资料，区分作品首发年与本版年代、发行地区与制造地。写明已核实的厂牌、编号和规格。'
    '老版、早期版、首版、首压、再版和重制分别核实，版权年或同编号不能证明首压。'
    '日版交代侧标，区分带侧标、原附现缺、原发行无侧标。仅确认实物无侧标就写“这份无侧标”，照片没拍到不能推断缺失。'
    '附件只列实有、确认缺失及特殊规格。品相只写核实的事实，不臆测无划痕、附件齐全或播放正常。'
    '直接写结论，不逐图描述、不转述背封或盘面文字，不加听法建议、生硬免责声明、核版过程或给助手的要求。'
    '疑点、证据、补拍和定价建议另列，不进公开标题和正文。交付或保存前逐条检查，删掉重复信息和套话。'
)

XIANYU_BROWSER = (
    '只有用户明确授权发布时才操作已登录的浏览器。先核对卖家账号、范围、逐件价格、运费和公开所在地，已确认的设置在本批复用。'
    '按用户顺序逐件处理。用副本 ID 关联价格和照片，不靠列表位置。核对 Obi 库存和闲鱼在售、审核中及已发布记录，'
    '逐件对应副本 ID 与 get_listing_package 的 xianyuItemId，同名多份要比对版号和实拍。列表与详情冲突时复查详情并列出差异。重复、归属不明或状态有变时跳过并说明。'
    '发布前把在售列表交给 check_on_sale 查重，再用 prepare_listing 取最新资料，补齐 missing，核对 sameAlbum。'
    '用 https://www.goofish.com/publish 上传本副本原图，核对首图、顺序和张数。只有描述框时标题放首行，空行后填正文。'
    '核对实际类目、必填属性、价格、运费、自提和所在地，不猜品相、原价或其他未知属性。'
    '每件只点一次发布。验证或限流时暂停，超时先查卖家记录，禁止盲目重发。'
    '商品页核实在线后，核对卖家、照片、描述、成交前标价和运费，用 record_listing_receipt 登记商品号、最新副本版本和核实时间，再回读。'
    '已有回执的同一副本与商品，核实后用 update_listing_status 同步。已删除、待审核或结果不明时保留商品链接和副本对应关系，不标在线。回执失败只核对并补登，不再发布。最后分列已上线、待审核、跳过和失败项。'
)

# 实际发布时摸清的网页行为，写在 prepare_listing 里，改版后以页面为准
XIANYU_PAGE = (
    '闲鱼网页的已知行为，改版后以实际页面为准：'
    '照片一次只收一张，传完等出现新的上传框再传下一张，最后核对张数和顺序。提示图片含二维码时停下，请用户换图。'
    '填完描述会自动选分类和存储介质，都要核对。CD 通常已选对。黑胶常被归到「收藏-老唱片胶片」，改成「电子音乐唱片/专辑」，存储介质选「LP黑胶唱片」。'
    '运费每次重新选，服务承诺默认不开，用户要求才开。发布后跳到商品页，网址里的 id 就是商品号。'
)

PROMPTS = [
    {'name':'xianyu_sync', 'title':'按需同步闲鱼', 'scopes':{'listing:read','listing:sync'},
     'description':'核对闲鱼与 Obi，能力不足时保留账本并说明时效。', 'arguments':[],
     'text':'请同步闲鱼。' + GUIDE + RULES},
    {'name': 'xianyu_listing', 'title': '闲鱼上架到入账', 'scopes': {'listing:read', 'trading:write'},
     'description': '准备单张或批量闲鱼上架资料。经明确授权后由具备浏览器能力的客户端逐件发布、核验并登记回执。',
     'arguments': [{'name': 'record', 'description': '要卖的唱片：编号、条码或艺人与专辑名', 'required': True}],
     'text': '''帮我处理这张唱片的闲鱼上架：{record}

''' + LISTING_STYLE + '''

按我本次指定的范围处理。准备资料时，先确认具体副本，有多个无法区分的副本就请我选择。交付标题、描述、建议顺序的实拍图、售价和运费建议。品相只写已核实的重点，待确认的单独提出。发布前把文案、价格和运费方式给我确认。只做准备时，交付到此为止。

''' + GUIDE + XIANYU_BROWSER + XIANYU_PAGE + '''

付款、收货与到账只登记已核实的事实。记录有冲突时告诉我需要核对什么。最后说明已完成的环节、交付物及账本实际变化。'''},
    {'name': 'check_before_buying', 'title': '买前查重复', 'scopes': {'collection:read'},
     'description': '买之前查我是否已经有这张，或以前买过。',
     'arguments': [{'name': 'record', 'description': '唱片编号、条码或艺人与专辑名；可以是多张', 'required': True}],
     'text': '''我在考虑买：{record}

请核对是否已经持有或曾经买过。有唱片编号或条码时优先按它们核对，同时区分介质。
逐张告诉我持有或在途的份数、是否曾买过后卖出或移除，以及哪些没有查到买入记录。同名但版本不确定的单独标出。'''},
    {'name': 'purchase_scouting', 'title': '采购时挑出值得买的', 'scopes': {'insight:read'},
     'description': '在唱片网站上挑货：用我的买卖历史估算落地成本和预计利润，排出短名单。',
     'arguments': [{'name': 'source', 'description': '要浏览的网站、店铺或页面链接', 'required': True},
                   {'name': 'budget', 'description': '预算或数量上限（可选）', 'required': False}],
     'text': '''帮我在这里挑值得买的唱片：{source}
预算或数量：{budget}

请按预算给我一份短名单。结合商品标价和版次、当前持有、历史成本、利润与周转判断，通常跳过已有在库的候选。需要批量评估时可用 evaluate_candidates；缺少可靠成交样本时，可用外部已成交行情补充并注明依据。

每条给商品链接、标价、估算落地成本、预计利润和入选理由。数据不足的估算明确标出，交付到短名单为止，由我决定是否购买。我决定买下、且你有 draft_purchase 时，可以把我选中的几张记成「待确认买入」草稿（带商品链接、标价、唱片编号或条码），我在 Obi 里核对后入账；不要替我下单。'''},
    {'name': 'domestic_stocktake', 'title': '国内盘点', 'scopes': {'inventory:read'},
     'description': '逐件过一遍国内实物：哪些还没上架、缺照片、版本没核对，给出整理清单。',
     'arguments': [{'name': 'focus', 'description': '只看某类（可选）：如「没上架的」「缺照片的」或某位艺人', 'required': False}],
     'text': '''帮我盘点国内实物库存。重点：{focus}

用 list_domestic_inventory 返回的 xianyuSync 列出同步时效，按 nextCursor 翻完全部，以 total 核对件数，不要只看第一页。逐件看上架标记、照片数量、唱片编号和条码。

交付一份整理清单：总件数与未上架数；没上架且已有照片、可以直接准备上架的；还没拍照的；唱片编号和条码都缺、需要核对版本的。每条给专辑、艺人和副本 id。只读不写，上架标记来自账本、未核对平台，请如实说明。'''},
    {'name': 'batch_correction', 'title': '批量校对标题和版号', 'scopes': {'record:correct'},
     'description': '按我给的清单或规则，逐件核对副本的专辑名和唱片编号，确认后再更正。',
     'arguments': [{'name': 'targets', 'description': '要校对的副本：清单、搜索词或规则（如「全角编号改半角」）', 'required': True}],
     'text': '''帮我校对这些副本的专辑名和唱片编号：{targets}

先用 find_copies 找到每一件（按 nextCursor 翻完），列出 id、当前专辑名、唱片编号和打算改成什么，同名多件或证据不足的单独标出。把改动表给我确认后，再逐件用 correct_record_metadata 提交，revision 用最新值。

遇到 stale_revision 先看返回的 current，和我核对后再重试；不要改发行版、照片、库存或交易。最后报告实际改了哪几件、改前改后，以及跳过的和原因。'''},
    {'name': 'find_album', 'title': '帮我找这张', 'scopes': {'reserve:read', 'reserve:write', 'catalog:read', 'reserve:add'},
     'description': '找一张专辑：先看委托里是谁要的，要登记且归属不明时让我点选；找到货时让我点选确认。',
     'arguments': [{'name': 'album', 'description': '艺人和专辑名即可', 'required': True}],
     'text': '''帮我找这张：{album}

默认不限版本，直接按作品找，不问我想要哪版。照片中的版号、JAN 和侧标仅供识别。先批量 resolve_albums，唯一命中直接采用，有歧义只让我选作品。用 list_wanted 查委托里有没有在找（status 用 open）。只有我要求登记且没说是谁要的，才调用 choose_wanted_target 让我点选：自己想要、某位客户的委托、或新客户；不要替我决定，也不要自己编客户称呼。仅在我要求登记时用 prepare_wanted 预览，add_wanted 只传 plan，回读核对。明确要求另行手机确认。

找货先给可买的商品、价格和链接。只有我明确提出版本条件时才按条件核对，未限定时不要因版次未知漏掉货源。有对应委托并找到合适的商品后，调用 show_find（itemId + 商品信息）让我点选：标记已找到，或记一笔待确认买入（连接有 purchase:draft 时）。不能显示卡片时用原生选项框，不要求打字。

最后报告：这张记在谁名下、现在的状态，以及实际写入了什么。'''},
]
BY_NAME = {p['name']: p for p in PROMPTS}


def visible(scopes):
    return [p for p in PROMPTS if p['scopes'] <= scopes]


def describe(p):
    return {k: p[k] for k in ('name', 'title', 'description', 'arguments')}


def render(p, arguments):
    values = {a['name']: str((arguments or {}).get(a['name']) or '').strip() for a in p['arguments']}
    missing = [a['name'] for a in p['arguments'] if a['required'] and not values[a['name']]]
    if missing:
        raise ValidationError('缺少参数：' + '、'.join(missing))
    text = p['text'].format(**{k: v or '未指定' for k, v in values.items()})
    return {'description': p['description'], 'messages': [{'role': 'user', 'content': {'type': 'text', 'text': text}}]}
