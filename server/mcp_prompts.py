"""MCP 提示模板（D-051）：声明常见场景的目标、交付与业务边界，由 Agent 选择工具。

模板只按令牌权限列出；内容改动时同步场景指南与站点 site/src/lib/api-mcp.ts。
"""
from domain import ValidationError

PROMPTS = [
    {'name': 'xianyu_listing', 'title': '闲鱼上架到入账', 'scopes': {'listing:read', 'trading:write'},
     'description': '为指定副本准备闲鱼上架资料，并按本次任务范围同步已经核实的上架或交易事实。',
     'arguments': [{'name': 'record', 'description': '要卖的唱片：编号、条码或艺人与专辑名', 'required': True}],
     'text': '''帮我处理这张唱片的闲鱼上架：{record}

按我本次指定的范围处理。准备资料时，先确认具体副本，有多个无法区分的副本就请我选择。交付标题、描述、建议顺序的实拍图、售价和运费建议。品相只写已核实的重点，待确认的单独提出。发布前把文案、价格和运费方式给我确认。只做准备时，交付到此为止。

等我确认并发布、且商品页核实在线后，才可在受托范围内登记上架。付款、收货与到账只登记已核实的事实。记录有冲突时告诉我需要核对什么。最后说明已完成的环节、交付物及账本实际变化。'''},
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

每条给商品链接、标价、估算落地成本、预计利润和入选理由。数据不足的估算明确标出，交付到短名单为止，由我决定是否购买。'''},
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
