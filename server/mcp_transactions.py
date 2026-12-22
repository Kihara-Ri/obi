"""把 MCP 的包裹、销售请求换成 storage 的命令。字段检查在这里，状态与金额规则仍只在 storage。"""
from contextlib import closing

from domain_reservation_ops import deliver
from domain import ValidationError, sale_prices
from . import mcp_ledger_reads as reads
from .operation_refs import fields


def transaction(h, store, kind, a):
    op = a.pop('action')
    summaries = []
    with closing(store.connect()) as db:
        if kind == 'manage_shipment':
            if op == 'create':
                fields(a, ['ids','date','method','currency','cost'], ['packing','packingCurrency','duty','dutyCurrency'])
                method = 'ship'
            elif op == 'update':
                fields(a,['id'],['method','date','add','remove','currency','cost','packing','packingCurrency','duty','dutyCurrency'])
                method = 'update_shipment'
            else:
                fields(a, ['id','date'] if op == 'arrive' else ['id'])
                method = 'shipment_action'
                a['action'] = op
            table = 'shipments'
        else:
            table = 'sales'
            if op == 'sell':
                fields(a,['ids','date','currency','channel'],['gross','prices','fees','postage','packing','reservation','orderId'])
                if ('prices' in a) == ('gross' in a):
                    raise ValidationError('总价与逐张成交价二选一')
                sale_prices(a.get('prices'), a['ids'])
                if 'reservation' in a:
                    if 'customer:write' not in h.mcp_caller[1] or 'reserve:read' not in h.mcp_caller[1]:
                        raise ValidationError('交付需要客户与定金及查委托权限')
                    doc = reads.reservations(store)
                    used = deliver(doc, a['reservation'], set(a['ids']), 'preview')
                    summaries.append(dict(personId=a['reservation'],deposit=used))
                method = 'sell'
            elif op == 'update':
                fields(a,['id'],['fees','postage','packing','prices'])
                method = 'update_sale'
            else:
                if op == 'refund':
                    fields(a,['id','date','refund'],['returned','unshipped','returnPostage'])
                    if a.get('returned') and a.get('unshipped'):
                        raise ValidationError('退货和未发货不可同时选择')
                elif op == 'return_postage':
                    fields(a,['id','returnPostage'])
                else:
                    fields(a, ['id','date'] if op == 'receive' else ['id'])
                a['action'] = op
                method = 'sale_action'
        if op == 'update' and len(a) == 1:
            raise ValidationError('请提供要修改的字段')
        if 'id' in a:
            before = store.get(db, table, a['id'])
            if before.get('reservation') and op in ('refund','cancel','undo_refund') and 'customer:write' not in h.mcp_caller[1]:
                raise ValidationError('这笔销售已交付客户，需要客户与定金权限')
            if before.get('xianyuOrder') and op == 'receive':   # 收货与到账是两项事实，由专用工具核对
                raise ValidationError('闲鱼订单请用 record_settlement 登记收货与到账')
            summaries.append(reads.pick(before,'id status method date gross cost currency'))
        for rid in a.get('ids',[])+a.get('add',[])+a.get('remove',[]):
            r = store.get(db, 'records', rid)
            summaries.append(reads.pick(r,'id revision title artist label status'))
    options = {}
    if method in ('sell','ship','update_shipment','update_sale'):
        options['prepared'] = store.prepare_financial(method, a)
    return method, a, options, dict(action=op, values=a, targets=summaries, quote=options.get('prepared',{}).get('quote'))
