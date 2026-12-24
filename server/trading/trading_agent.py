"""外部订单事实与账本动作的 HTTP 边界。"""
from server.auth.agent_auth import scope_guard


authorize_trading_agent = scope_guard('trading:write', '交易同步 Agent')


def api_listing_receipt(h, svc, body):
    h.send(svc.store.record_xianyu_listing(body))


def api_paid_order(h, svc, body):
    h.send(svc.store.record_xianyu_order(body))


def api_order_settlement(h, svc, body):
    h.send(svc.store.record_xianyu_settlement(body))
