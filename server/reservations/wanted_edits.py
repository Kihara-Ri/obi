"""Compare-and-set patches. Metadata can only fill holes, edits require an owner decision."""
from audit_actor import acting_as
from domain import ConflictError, ValidationError
from domain_reservations import _text
from . import wanted
from .wanted_catalog import selected, identity
from .wanted import snapshot
from server.auth.agent_auth import full_access
from server.operations.operation_refs import fields

TEXT = ('requirement', 'note')
META = ('albumId', 'source', 'year', 'cover')
BASE = ('id', 'personId', 'orderId', 'artist', 'title', *TEXT)


def locate(doc, expected):
    fields(expected, BASE, META)
    owner, order, item = wanted.find(doc, expected['id'])
    current = dict(item, personId=owner['personId'], orderId=order['id'])
    if any(current.get(k) != v for k, v in expected.items()):
        raise ConflictError('条目归属或旧值不符，请保留现状并核对')
    return owner, order, item


def patch(doc, expected, changes):
    owner, order, item = locate(doc, expected)
    return dict(id=item['id'], personId=owner['personId'], orderId=order['id'], name=owner['name'],
                artist=item['artist'], title=item['title'], orderCreatedAt=order.get('createdAt'),
                before={k: item.get(k) for k in changes}, after=changes)


def commit(svc, plan, label):
    def change(doc, apply):
        for diff in plan['changes']:
            owner, order, item = wanted.find(doc, diff['id'])
            current = dict(item, personId=owner['personId'], orderId=order['id'])
            if any(current.get(k) != v for k, v in diff['before'].items()) or any(
                    current[k] != diff[k] for k in BASE[:5]):
                raise ConflictError('委托已变化')
            item.update(diff['after'])
        return (label if any(d['after'] for d in plan['changes']) else None), plan
    doc = svc.store.change_reservations({'expectedRevision': plan['revision']}, planned=change)
    from server.cover_store import warm
    warm(svc, [d['after'] for d in plan['changes'] if d['after'].get('cover')])
    return dict(revision=doc['revision'], changes=plan['changes'],
                items=[wanted.view(*wanted.find(doc, d['id'])) for d in plan['changes']])


def repair(h, svc, args):
    if 'plan' in args:
        fields(args, ['plan'])
        from server.write_control import WRITE_LOCK
        with WRITE_LOCK:
            return svc.operation_refs.commit(h.operation_principal, 'repair', args['plan'],
                                             lambda plan: commit(svc, plan, '修复委托资料'),
                                             lambda receipt: snapshot(svc.store, receipt['revision']))
    fields(args, ['revision', 'items'], ['dryRun'])
    items = args['items']
    if args.get('dryRun', True) is not True or not isinstance(items, list) or not 1 <= len(items) <= 20:
        raise ValidationError('先预览 1–20 张，再仅传 plan 提交')
    doc = snapshot(svc.store, args['revision'])
    changes, seen, lookup = [], set(), []
    for request in items:
        fields(request, ['expected'], ['candidate', 'clear', 'coverOnly', 'coverCandidate', 'coverEvidence'])
        expected = request['expected']
        _, _, item = locate(doc, expected)
        if item['id'] in seen: raise ValidationError('重复的修复目标')
        seen.add(item['id'])
        if 'coverCandidate' in request or 'coverEvidence' in request:
            from .wanted_cover_review import reviewed
            url, proof = reviewed(h, svc, item, request)
            changes.append(dict(patch(doc, expected, {'cover': url}), coverProof=proof))
            continue
        clear = request.get('clear', [])
        if not isinstance(clear, list) or any(k not in TEXT for k in clear):
            raise ValidationError('只能清空版本要求和备注')
        if clear and (not item.get('via', '').startswith('MCP · ') or svc.store.wanted_text_reviewed(item['id'])):
            raise ValidationError('只能清理经 Agent 添加的误填字段')
        delta = {k: '' for k in clear if item[k]}
        if 'candidate' in request:
            if 'catalog:read' not in h.mcp_caller[1]: raise ValidationError('补目录资料需要 catalog:read')
            album = selected(h, svc, request['candidate'])
            if identity(item) != identity(album) or any(item.get(k) and item[k] != album.get(k)
                                                       for k in ('source', 'albumId', 'year') if album.get(k)):
                raise ValidationError('作品或现有资料不一致，不能自动补全')
            delta.update({k: album[k] for k in META if not item.get(k) and album.get(k)})
        changes.append(patch(doc, expected, delta))
        if 'coverOnly' in request:
            if request['coverOnly'] is not True or clear or 'candidate' in request:
                raise ValidationError('仅补封面时只传 expected 和 coverOnly=true')
            if 'catalog:read' not in h.mcp_caller[1] or not item.get('albumId'):
                raise ValidationError('补封面需要已有目录编号和 catalog:read')
        if ('candidate' in request or request.get('coverOnly')) and not item.get('cover') and not delta.get('cover'):
            lookup.append((changes[-1], {**item, **delta}))
    from .wanted_artwork import enrich
    enrich(svc, [row for _, row in lookup])
    for diff, row in lookup:
        if row.get('cover'):
            diff['before']['cover'] = None
            diff['after']['cover'] = row['cover']
    plan = dict(revision=doc['revision'], changes=changes)
    ref = svc.operation_refs.issue(h.operation_principal, 'repair', plan)
    return dict(plan, dryRun=True, plan=ref, expiresAt=svc.operation_refs.read(h.operation_principal, 'repair', ref)['expiresAt'])


def _confirmer(svc):
    if not svc.wanted_allow_edits or not svc.oauth or not (svc.public_origin or '').startswith('https://'):
        raise ValidationError('未开启手机确认，请由所有者在 Obi 内编辑')
    with svc.oauth.database() as db:
        owner = svc.auth.oauth_owner(db)
    if not owner: raise ValidationError('请先绑定所有者')
    return owner


def propose(h, svc, args):
    fields(args, ['expected', 'revision', 'changes'])
    direct = full_access(h.mcp_caller[1])
    if not direct:
        owner = _confirmer(svc)
    doc = snapshot(svc.store, args['revision'])
    fields(args['changes'], [], TEXT)
    changes = {}
    for k, v in args['changes'].items():
        if not isinstance(v, str): raise ValidationError('请输入文字')
        changes[k] = _text(v, k, 200 if k == 'requirement' else 500)
    if not changes: raise ValidationError('需要明确修改的字段')
    diff = patch(doc, args['expected'], changes)
    plan = dict(revision=doc['revision'], changes=[diff])
    if direct:   # 完整管理直接生效（D-070），旧值与清单版本仍在提交时复核
        from server.write_control import WRITE_LOCK
        with WRITE_LOCK:
            return dict(commit(svc, plan, '直接修改委托'), pending=False, committed=True)
    value = dict(plan=plan, actor=h.mcp_actor, principal=h.operation_principal)
    ref = svc.operation_refs.issue(owner, 'edit', value)
    return dict(pending=True, changes=[diff], confirmationUrl=svc.public_origin + '/oauth/consent#edit=' + ref)


def review(svc, owner, ref, decision):
    with svc.operation_refs.lock:
        row = svc.operation_refs.read(owner, 'edit', ref)
        value = row['value']
        kind, client, key = value['principal']
        if kind == 'grant':
            active = all(svc.oauth.grant_active(key, svc.public_origin + '/mcp', scope)
                         for scope in ('reserve:edit', 'reserve:read'))
        else:
            active = svc.agent_clients.has_scopes(key, client, {'reserve:edit', 'reserve:read'})
        if not active or not svc.wanted_allow_edits: raise ValidationError('授权已失效')
        plan = value['plan']
        snapshot(svc.store, plan['revision'])
        if decision is None:
            return dict(name=value['actor'], expiresAt=row['expiresAt'], diff=plan['changes'][0])
        if decision not in ('once', 'deny'): raise ValidationError('仅可确认本次修改')
        del svc.operation_refs.rows[ref]
        if decision == 'deny': return {'decision': 'deny'}
        with acting_as(value['actor']):
            return commit(svc, plan, '手机确认修改委托')
