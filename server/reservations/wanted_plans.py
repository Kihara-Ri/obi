"""Only server-issued album choices can enter a reservation plan."""
from domain import ValidationError, ConflictError
from domain_reservations import ME, find_order, find_person, _text
from . import wanted
from server.catalog.lookup_cache import text_key
from .wanted_catalog import identity, selected
from server.operations.operation_refs import fields


def same_work(left, right):
    if left.get('albumId') and left.get('source') == right.get('source'):
        return left['albumId'] == right['albumId']
    return identity(left) == identity(right)


def target_items(doc, target):
    fields(target, ['kind'], ['name', 'personId', 'orderId'])
    kind = target['kind']
    if kind == 'mine':
        fields(target, ['kind'])
        return doc['mine']
    if kind == 'new_customer':
        fields(target, ['kind', 'name'])
        name = _text(target['name'], '客户称呼', 60, True)
        if any(text_key(p['name']) == text_key(name) for p in doc['people']):
            raise ValidationError('已有同名客户，请核对后使用客户编号')
        return []
    if kind not in ('order', 'new_order'):
        raise ValidationError('需要明确的归属')
    fields(target, ['kind', 'personId'] + (['orderId'] if kind == 'order' else []))
    person = find_person(doc, target['personId'])
    if kind == 'order':
        return find_order(person, target['orderId'])['items']
    return [i for o in person['orders'] for i in o['items']]


def partition(doc, target, albums):
    place = target_items(doc, target)
    existing, fresh = [], []
    for album in albums:
        same = next((i for i in place if i['status'] != 'delivered' and
                     same_work(i, album)), None)
        if same:
            existing.append(same['id'])
        else:
            fresh.append(album)
    return existing, fresh


def prepare(h, svc, args):
    if set(args) == {'revision', 'candidates'}:
        from server.mcp.mcp_errors import error
        raise wanted.NeedsChoice(error('needs_choice', '请先让用户明确归属', hint='调用 list_wanted_targets 核对'))
    fields(args, ['revision', 'target', 'candidates'])
    refs = args['candidates']
    if not isinstance(refs, list) or not 1 <= len(refs) <= 20:
        raise ValidationError('需要 1–20 个目录候选')
    doc = wanted.snapshot(svc.store, args['revision'])
    albums = []
    for ref in refs:
        album = selected(h, svc, ref)
        if not any(same_work(a, album) for a in albums):
            albums.append(dict(album))
    existing, fresh = partition(doc, args['target'], albums)
    from .wanted_artwork import enrich
    enrich(svc, fresh)
    from .wanted_cover_review import check_urls
    checks = check_urls(svc, fresh + [wanted.find(doc, key)[2] for key in existing])
    plan = dict(revision=doc['revision'], target=args['target'], albums=albums, artChecks=checks)
    ref = svc.operation_refs.issue(h.operation_principal, 'add', plan)
    return dict(plan=ref, revision=doc['revision'], target=plan['target'], existing=existing, adding=fresh,
                expiresAt=svc.operation_refs.read(h.operation_principal, 'add', ref)['expiresAt'])


def add(h, svc, args):
    fields(args, ['plan'])
    refs = svc.operation_refs

    def execute(plan):
        target = plan['target']
        kind = target['kind']
        ids, existing = [], []

        def change(doc, apply):
            known, fresh = partition(doc, target, plan['albums'])
            existing.extend(known)
            if not fresh: return None, {}
            items = [dict(a, via=h.mcp_actor[:80]) for a in fresh]
            if kind in ('mine', 'order'):
                req = dict(action='add_items', personId=target.get('personId', ME), orderId=target.get('orderId', ME))
            else:
                customer = {'name': target['name']} if kind == 'new_customer' else {'id': target['personId']}
                req = dict(action='new_order', customer=customer, order={})
            before = {i['id'] for _, _, i in wanted.entries(doc)}
            req.update(items=items, expectedRevision=plan['revision'])
            label, _ = apply(req)
            ids.extend(i['id'] for _, _, i in wanted.entries(doc) if i['id'] not in before)
            if len(ids) != len(items): raise ConflictError('委托新增数量不一致')
            return label, dict(req, addedIds=ids)

        doc = svc.store.change_reservations({'expectedRevision': plan['revision']}, planned=change)
        rows = {i['id']: wanted.view(o, order, i) for o, order, i in wanted.entries(doc)}
        from server.cover_store import warm
        warm(svc, [rows[i] for i in ids])
        first = rows[(ids + existing)[0]]
        created = dict(person=bool(ids) and kind == 'new_customer', order=bool(ids) and kind.startswith('new_'))
        from .wanted_cover_review import follow_up
        review = follow_up(plan, [rows[i] for i in ids + existing])
        return dict(view='added', coverFollowUp=review, missingCovers=[i for i in ids if not rows[i].get('cover')],
                    added=[rows[i] for i in ids], existing=[rows[i] for i in existing],
                              target=dict(first['owner'], orderId=first['orderId']), created=created,
                              revision=doc['revision'], undo=args['plan'] if ids and 'reserve:write' in h.mcp_caller[1] else None)

    return refs.commit(h.operation_principal, 'add', args['plan'], execute,
                       lambda receipt: wanted.snapshot(svc.store, receipt['revision']))


def withdraw(h, svc, args):
    fields(args, ['plan'])
    with svc.operation_refs.lock:
        row = svc.operation_refs.read(h.operation_principal, 'add', args['plan'])
        done = row.get('receipt')
        if not done or not done['undo']: raise ValidationError('只能撤销本连接刚完成的新增')
        if 'undone' in row: return row['undone']
        revision, target = done['revision'], done['target']
        ids = [i['id'] for i in done['added']]
        def change(doc, apply):
            base = dict(expectedRevision=revision, personId=target['personId'])
            for iid in ids:
                apply(dict(base, action='delete_item', itemId=iid))
            if done['created']['order']:
                apply(dict(base, action='delete_order', orderId=target['orderId']))
            if done['created']['person']:
                apply(dict(base, action='delete_person'))
            return '撤销委托新增', dict(itemIds=ids, target=target)
        doc = svc.store.change_reservations({'expectedRevision': revision}, planned=change)
        row['undone'] = dict(withdrawn=ids, revision=doc['revision'])
        return row['undone']
