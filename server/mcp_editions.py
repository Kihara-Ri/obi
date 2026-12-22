"""Treat the image as evidence for one physical copy, never as a customer preference."""
from contextlib import closing
from datetime import date
import re

from twins import UUID
from domain import ConflictError, ValidationError, clean_record, digital_release, region_code
from .catalog_numbers import catalog_number_keys
from .edition_conflicts import compare, require_settled
from .listing_context import copy_basis, sales_copy
from .listing_photos import listing_record
from .mcp_ledger_reads import pick, page
from .record_release import prepare_release_update, release_catalog, release_identity
from .record_requirements import OBI_CHOICES, check_save, metadata_needs
from .operation_refs import fields
from .purchase_drafts import pending

COPY = 'artist title releaseYear version pressing obi condition manufacturedIn'
INFO = 'barcode catalogNumber country countryOverride releaseDate edition label format discCount matrix packaging extras observations'


def issue(h, svc, kind, value):
    return svc.operation_refs.issue(h.operation_principal, kind, value)


def resolve(h, svc, kind, ref):
    return svc.operation_refs.read(h.operation_principal, kind, ref)['value']


def search(h, svc, a):
    from . import catalog_queries
    from twins import clean_barcode
    medium = a.get('medium', 'cd')
    if 'barcode' in a:
        fields(a, ['barcode'], ['medium'])
        code = clean_barcode(a['barcode'])
        if not code:
            raise ValidationError('请输入完整条码')
        rows, sources = catalog_queries.lookup_sources(svc, code, '', lambda rows: [r for r in rows if r['identifierMatch']],
                                       medium=medium)
    elif 'catalogNumber' in a:
        fields(a, ['catalogNumber'], ['medium'])
        found = catalog_queries.catalog_number_lookup(svc, a)
        rows, sources = found['candidates'], found['sources']
    else:
        fields(a, ['artist', 'title'], ['medium'])
        from .mcp_catalog_search import by_title
        rows, sources = by_title(svc, release_catalog(svc), a, medium)
    rows = [r for r in rows if not r['id'].startswith(('itunes-', 'deezer-'))
            and not digital_release(r.get('releaseInfo', {}))]
    return dict(sources=sources, candidates=[dict(r, candidate=issue(h, svc, 'edition', r)) for r in rows[:25]])


def _candidate_details(svc, ident):
    info = release_catalog(svc).release_details(ident)
    # MusicBrainz uses the lookup UUID as the key, outside its normalized details.
    if UUID.fullmatch(ident) and not release_identity(info):
        return {**info, 'musicBrainzReleaseId': ident}
    return info


def details(h, svc, a):
    row = resolve(h, svc, 'edition', a['candidate'])
    return dict(artist=row.get('artist'), title=row.get('title'),
                releaseInfo=_candidate_details(svc, row['id']))


def covers(h, svc, a):
    region = a.get('country', 'AUTO')
    rows = svc.covers.search(a['title'], a['artist'], region).get('candidates', [])
    return dict(candidates=[dict(pick(r, 'title artist year thumbnail provider exact'),
                                 coverCandidate=issue(h, svc, 'art', dict(r))) for r in rows[:10]])


def copies(_h, svc, a):
    with closing(svc.store.connect()) as db:
        records = svc.store.rows(db, 'records')
    rows = []
    for r in records:
        if r['status'] == 'trash' or a.get('id', r['id']) != r['id']:
            continue
        info = r.get('releaseInfo') or {}
        text = [r.get('artist'), r.get('title'), r.get('label'), info.get('barcode'), info.get('catalogNumber')]
        if a.get('q', '').casefold() not in ' '.join(filter(None, text)).casefold():
            continue
        row = pick(r, 'id revision label status photoCount ' + COPY)
        row.update(releaseInfo=pick(info, INFO), missing=metadata_needs(r), hasCover=bool(r.get('cover')))
        row['unverified'] = [k for k in ('releaseYear','releaseDate','catalogNumber','label','matrix','edition','manufacturedIn')
                             if not (r.get(k) or info.get(k))]
        if 'id' in a:
            row.update(pick(r, 'note noteAlbum storage vinyl packaging photoRevision'), releaseInfo=info,
                       evidence=r.get('editionEvidence', {}))
        rows.append(row)
    return page(rows, a)


def edition(h, svc, a, old):
    item = pick(a, COPY)
    info = pick(a, INFO)
    evidence = a['evidence']
    changed = set(item) | set(info) | (a.keys() & {'candidate', 'coverCandidate', 'manualRelease', 'pendingRelease'})
    if any(re.search(r'猜测|可能是|疑似|不确定|大概|不详|不清楚|待核实', value) for value in evidence.values()):
        raise ValidationError('不确定的字段请省略，补充证据后再写入')
    if not changed or set(evidence) != changed:
        missing = '、'.join(sorted(changed - evidence.keys()))
        extra = '、'.join(sorted(evidence.keys() - changed))
        raise ValidationError('每个资料字段都须提供对应证据，只提交有依据的字段'
                              + (f'。evidence 缺少 {missing}' if missing else '')
                              + (f'。evidence 多出 {extra}' if extra else ''))
    if 'manufacturedIn' in a and not re.search(r'made in|manufactured in|pressed in|製造|生产|制造|产地|压片', evidence['manufacturedIn'], re.I):
        raise ValidationError('制造地需要实物产地标记或明确的压片资料，不能由发行地推断')
    for k in ('country', 'countryOverride', 'manufacturedIn'):
        if k in a and (not region_code(a[k]) or region_code(a[k]) in ('XU', 'XW', 'XE') and k == 'manufacturedIn'):
            raise ValidationError(f'{k} 请用有效的两位地区代码，如日本 JP')
        if k in a:
            (item if k == 'manufacturedIn' else info)[k] = region_code(a[k])
    if 'releaseDate' in info:
        parts = info['releaseDate'].split('-')
        date.fromisoformat('-'.join(parts + ['01']*(3-len(parts))))
    if 'obi' in a and a['obi'] not in OBI_CHOICES:
        raise ValidationError('请按实物填写带侧标或无侧标')
    if 'coverCandidate' in a:
        token = resolve(h, svc, 'art', a['coverCandidate'])['token']
        item['coverToken'] = token
    previous = old.get('releaseInfo') or {}
    base = previous
    conflicts = []
    modes = a.keys() & {'candidate', 'manualRelease', 'pendingRelease'}
    if len(modes) > 1:
        raise ValidationError('发行版选择冲突')
    if 'candidate' in a:
        candidate = resolve(h, svc, 'edition', a['candidate'])
        base = _candidate_details(svc, candidate['id'])
        if not old and not (item.get('title') and item.get('artist')):
            raise ValidationError('请核对艺人与专辑名')
        if candidate['id'].startswith(('itunes-', 'deezer-')) or digital_release(base) or release_identity(base) != candidate['id']:
            raise ValidationError('须选择已核实的实体发行版')
        for k in ('matrix', 'extras', 'observations'):
            if previous.get(k) and not base.get(k):
                base = {**base, k:previous[k]}
    if 'catalogNumber' in a and release_identity(base) and base.get('catalogNumber') and not (
                catalog_number_keys(a['catalogNumber']) & catalog_number_keys(base['catalogNumber'])):
        raise ValidationError('实物编号与发行版不符')
    if 'candidate' in a:
        if old and release_identity(previous) != candidate['id']:
            base, conflicts = compare(previous, base, a)
    elif modes:
        if release_identity(previous):
            raise ValidationError('不能以手工信息解除已有绑定')
        base = {**previous, 'manualRelease': a.get('manualRelease',''), 'pendingRelease': a.get('pendingRelease','')}
    if modes or info:
        item['releaseInfo'] = prepare_release_update(svc, {**base, **info}, previous)
        if 'country' in info and info['country'] not in (item['releaseInfo']['country'], item['releaseInfo']['countryOverride']):
            raise ValidationError('发行地区与目录不符，请核对后使用 countryOverride')
    require_settled(conflicts, {**old, **item})
    proof = dict(old.get('editionEvidence') or {})
    if modes:
        proof = {k:v for k,v in proof.items() if k in COPY.split() or k in ('matrix','extras','observations','coverCandidate')}
    for k, source in evidence.items():
        proof[k] = dict(source=source, value=a[k] if k not in ('candidate','coverCandidate') else
                        (release_identity(base) if k == 'candidate' else 'cover'))
    item['editionEvidence'] = proof
    return item


def prepare(h, svc, a, writing=False):
    with closing(svc.store.connect()) as db:
        old = svc.store.get(db, 'records', a['id'])
    if old['revision'] != a['revision'] or old['status'] == 'trash':
        raise ConflictError('副本已变更，请重新核对')
    patch = pick(a, 'id revision')
    if writing:
        listing_record(svc.store, a['id'], expected_revision=a['revision'])
        # 落库会先经 clean_record 补齐旧记录缺的字段，指纹须按补齐后的资料算，否则刚保存就误标待复核（D-069）
        patch['salesCopy'] = dict(title=a['title'], body=a['body'], basis=copy_basis(clean_record(old)))
        return patch, dict(targets=[pick(old, 'artist title label')], before=sales_copy(old), after=pick(a, 'title body'))
    patch.update(edition(h, svc, a['changes'], old))
    check_save(patch, old, None, metadata_only=True)   # 与编辑表单同一套必填口径
    clean_record({**old, **patch})
    return patch, dict(targets=[pick(old, 'artist title label')], before=pick(old, COPY+' releaseInfo'), after=pick(patch, COPY+' releaseInfo'),
                       evidence=patch['editionEvidence'], coverChanged='coverToken' in patch)


def purchases(h, svc, a):
    svc.store.require_module('acquisition')
    rows = []
    with closing(svc.store.connect()) as db:
        modules = svc.store.meta_get(db, 'modules-v1')
        waiting = {d['id'] for d in pending(svc.store, db)}
    for raw in a['items']:
        row = {k:v for k,v in raw.items() if k != 'album'}
        if modules is not None and not modules['circulation'] and (row['currency'] != 'CNY' or row['status'] != 'domestic'):
            raise ValidationError('海外周转未启用，只能录入国内人民币买入')
        if 'purchaseDraft' in row and row['purchaseDraft'] not in waiting:
            raise ValidationError('这张买入草稿已经入账或被丢弃')
        row.update(edition(h, svc, raw['album'], {}))
        check_save(row, None, modules)
        clean_record(row)
        rows.append(row)
    return dict(items=rows), dict(items=[{k:v for k,v in r.items() if k != 'coverToken'} for r in rows])
