"""采购评估 MCP 工具。"""
from server.insights.insight_api import evaluate_candidates, purchase_profile
from .mcp_schemas import CANDIDATE, EVALUATION, HALF_LIFE, PROFILE, READ, obj


def tools(tool):
    return [
        tool('get_purchase_profile', '读采购画像', 'insight:read',
             '读取采购评估所需的汇总：当前与实付日元汇率、按 CD/LP 的每张国际运费与整批费用、国内寄出运费、平台扣费率、'
             '周转天数、近期最赚钱的艺人与厂牌。统计按日期近期加权，只给汇总。',
             obj({'halfLifeDays': HALF_LIFE}), PROFILE, lambda h, svc, args: purchase_profile(svc, args), READ),
        tool('evaluate_candidates', '评估采购候选', 'insight:read',
             '把唱片网站上的 1–50 条候选交给 Obi：是否已有（在库/在途）、同版本或同专辑的历史成本与净收入、'
             '落地成本拆分与预计利润。尽量给唱片编号或条码、介质和标价。只有 1 条样本时金额为区间；'
             '没卖过时预计利润为 null，请用外部行情补。Obi 不保存候选。',
             obj({'candidates': {'type': 'array', 'minItems': 1, 'maxItems': 50, 'items': CANDIDATE},
                  'halfLifeDays': HALF_LIFE}, ['candidates']), EVALUATION, lambda h, svc, args: evaluate_candidates(svc, args), READ),
    ]
