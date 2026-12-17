"""Two-step commands for MCP. Only server-issued plans reach ledger transactions."""
from contextlib import closing
from copy import deepcopy

from domain_reservation_ops import deliver
import domain_reservations as reservations
from domain import ConflictError, NotFoundError, ValidationError, sale_prices
from .listing_context import copy_basis
from .listing_photos import listing_record
from . import mcp_editions as editions, mcp_ledger_reads as reads
from .operation_refs import fields
from .operation_checks import receipt, validate

COPY_WRITES = frozenset(('update_edition', 'save_listing_copy'))


def customer(store, a):
    doc = reads.reservations(store)
    if doc['revision'] != a['revision']:
        raise ConflictError('委托已变更')
    base = dict(expectedRevision=doc['revision'])
    if 'name' in a:
        fields(a, ['name','revision'])
        if any(p['name'].strip() == a['name'].strip() for p in doc['people']):
            raise ValidationError('已有同名客户，请核对')
        return dict(base, action='save_person', person={'name':a['name']}), a
    fields(a, ['personId','orderId','revision','itemId','deposit'])
    person = reservations.find_person(doc,a['personId'])
    order = reservations.find_order(person,a['orderId'])
    if not any(i['id']==a['itemId'] and i['status']!='delivered' for i in order['items']):
        raise ValidationError('请选择这次委托中未交付的条目')
    data = reads.pick(order, 'id due note deposit')
    item = next(i for i in order['items'] if i['id']==a['itemId'])
    command = dict(base, action='save_order', personId=person['id'], order=dict(data,deposits={a['itemId']:a['deposit']}))
    return command, dict(a, targets=[dict(reads.pick(item,'artist title'), name=person['name'])])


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
                fields(a,['id','date'])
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
                else:
                    fields(a,['id','date'])
                a['action'] = op
                method = 'sale_action'
        if op == 'update' and len(a) == 1:
            raise ValidationError('请提供要修改的字段')
        if 'id' in a:
            before = store.get(db, table, a['id'])
            if before.get('reservation') and op == 'refund' and 'customer:write' not in h.mcp_caller[1]:
                raise ValidationError('客户交付退款需要客户与定金权限')
            if before.get('xianyuOrder'):
                raise ValidationError('请通过闲鱼专用工具同步订单')
            summaries.append(reads.pick(before,'id status method date gross cost currency'))
        for rid in a.get('ids',[])+a.get('add',[])+a.get('remove',[]):
            r = store.get(db, 'records', rid)
            summaries.append(reads.pick(r,'id revision title artist label status'))
    options = {}
    if method in ('sell','ship','update_shipment','update_sale'):
        options['prepared'] = store.prepare_financial(method, a)
    return method, a, options, dict(action=op, values=a, targets=summaries, quote=options.get('prepared',{}).get('quote'))


def prepare(h, svc, name, a):
    if name in ('update_edition','save_listing_copy','record_purchases'):
        data, preview = (editions.purchases(h,svc,a) if name == 'record_purchases'
                         else editions.prepare(h,svc,a,name == 'save_listing_copy'))
        return 'save', data, dict(agent_fields=True), preview
    if name == 'manage_customer':
        data, preview = customer(svc.store,a)
        return 'change_reservations', data, {}, preview
    return transaction(h,svc.store,name,a)


def snapshot(store, name, data):
    if name not in COPY_WRITES:
        return store.fingerprint()
    try:
        if name == 'save_listing_copy':
            record = listing_record(store, data['id'], expected_revision=data['revision'])
        else:
            with closing(store.connect()) as db:
                record = store.get(db, 'records', data['id'])
    except NotFoundError as error:
        raise ConflictError('副本已不存在，请重新核对') from error
    if record['revision'] != data['revision'] or record['status'] == 'trash':
        raise ConflictError('副本已变更，请重新核对')
    return data['id'], record['revision'], record['status'], copy_basis(record)


def check_snapshot(store, name, data, stamp):
    if snapshot(store, name, data) != stamp:
        raise ConflictError('副本已变更，请重新核对' if name in COPY_WRITES else '账本已变更，请重新读取后核对')


def handler(name, schema, read=None):
    def run(h, svc, args):
        if read:
            validate(args, schema)
            return read(h, svc, args)
        from .write_control import WRITE_LOCK
        refs = svc.operation_refs
        principal = (h.operation_principal, tuple(sorted(h.mcp_caller[1])))
        store = svc.store
        if 'plan' not in args:
            fields(args, ['input'])
            validate(args['input'],schema)
            if name == 'save_listing_copy':
                refs.package(h.operation_principal, args['input'], require=True)
            stamp = snapshot(store, name, args['input'])
            method, data, options, preview = prepare(h,svc,name,deepcopy(args['input']))
            check_snapshot(store, name, data, stamp)
            ref = refs.issue(principal, name, (stamp, method, data, options))
            row = refs.read(principal, name, ref)
            refs.review(row, h, args['input'], preview)
            return dict(view='review', operation=name, input=args['input'], plan=ref, preview=preview,
                        approvalRequired=True, committed=False, expiresAt=row['expiresAt'])
        fields(args,['plan'])
        row = refs.read(principal,name,args['plan'])
        stamp, method, data, options = row['value']
        h.target = data if name in COPY_WRITES else {}
        if 'receipt' in row:
            h.stage = '回放'
            return row['receipt']
        refs.require_approval(row)
        data = deepcopy(data)
        # Keep image data out of the plan cache and perform network I/O outside the ledger lock.
        if method == 'save':
            for item in data.get('items', [data]):
                if token := item.pop('coverToken', None):
                    with refs.lock:
                        if 'receipt' in row:
                            return row['receipt']
                        check_snapshot(store, name, data, stamp)
                    item['cover'] = svc.covers.download(token)['cover']
        def execute(_plan):
            check_snapshot(store, name, data, stamp)
            result = getattr(store, method)(data, **options)
            return receipt(store, name, data, result)

        with WRITE_LOCK:
            if 'receipt' in row:
                h.stage = '回放'
            return refs.commit(principal, name, args['plan'], execute)
    return run
