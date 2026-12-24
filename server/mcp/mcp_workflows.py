"""Two-step commands for MCP. Only server-issued plans reach ledger transactions."""
from copy import deepcopy

from domain import ConflictError, NotFoundError
from server.auth.agent_auth import full_access
from server.listing.listing_context import copy_basis
from server.inventory import copy_writes
from server.operations import preview_diff
from . import mcp_editions as editions, mcp_stock as stock
from . import mcp_collection as collection, mcp_customers as customers
from .mcp_transactions import transaction
from server.inventory.record_followup import find_shops, known_shops, prewarm
from server.operations.operation_refs import fields
from server.operations.plan_stamp import ledger_stamp
from server.operations.operation_checks import receipt, validate

COPY_WRITES = frozenset(('update_edition', 'save_listing_copy'))


def prepare(h, svc, name, a):
    if name == 'save_listing_copy':
        data, preview = copy_writes.prepare(svc.store,a)
        return 'save', data, dict(agent_fields=True), preview
    if name in ('update_edition','record_purchases'):
        data, preview = (editions.purchases(h,svc,a) if name == 'record_purchases'
                         else editions.prepare(h,svc,a))
        return 'save', data, dict(agent_fields=True), preview
    if name == 'manage_customer':
        data, preview = customers.command(svc.store,a)
        return 'change_reservations', data, {}, preview
    if name == 'manage_copies':
        return stock.copies(svc.store, a)
    if name == 'manage_purchase':
        return stock.purchase(svc.store, a)
    if name == 'manage_copy_details':
        return stock.details(svc.store, a)
    if name == 'manage_collection':
        return collection.command(svc, a)
    return transaction(h,svc.store,name,a)


def snapshot(store, name, data):
    if name not in COPY_WRITES:
        return ledger_stamp(store)
    if name == 'save_listing_copy':
        return copy_writes.snapshot(store, data)
    try:
        with store.reader() as db:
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
        from server.write_control import WRITE_LOCK
        refs = svc.operation_refs
        principal = (h.operation_principal, tuple(sorted(h.mcp_caller[1])))
        store = svc.store
        if 'plan' not in args:
            fields(args, ['input'])
            validate(args['input'],schema)
            if name == 'save_listing_copy':
                copy_writes.require_packages(refs, h.operation_principal, args['input'])
            stamp = snapshot(store, name, args['input'])
            method, data, options, preview = prepare(h,svc,name,deepcopy(args['input']))
            check_snapshot(store, name, data, stamp)
            ref = refs.issue(principal, name, (stamp, method, data, options))
            row = refs.read(principal, name, ref)
            # 完整管理由本人授权时一并同意直接入账；其他连接逐次等本人允许（D-070）。
            ask = not full_access(h.mcp_caller[1])
            if ask:
                refs.review(row, h, args['input'], preview)
            if name == 'update_edition':
                preview = preview_diff.edition(preview, args['input']['changes'])
            return dict(view='review', operation=name, input=args['input'], plan=ref, preview=preview,
                        approvalRequired=ask, committed=False, expiresAt=row['expiresAt'])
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
        saved = [dict(item) for item in data.get('items', [data])] if method == 'save' else []
        known = known_shops(svc) if saved else set()

        def execute(_plan):
            check_snapshot(store, name, data, stamp)
            result = method(svc, data) if callable(method) else getattr(store, method)(data, **options)
            return receipt(store, name, data, result)

        with WRITE_LOCK:
            replay = 'receipt' in row
            if replay:
                h.stage = '回放'
            done = refs.commit(principal, name, args['plan'], execute)
        if not replay and method in ('save', 'bulk'):
            find_shops(svc, saved, known)
            prewarm(svc)
        return done
    return run
