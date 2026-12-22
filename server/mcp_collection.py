"""艺人身份、作品关联、展示组、喜欢、功能模块、店铺图标和 3D 实体。写入都走界面同一批 storage 命令。

联网核对放在预览阶段，提交时只写库并复核旧值：提交持有账本写锁，期间不能联网。
"""
from contextlib import closing

from domain import ConflictError, MODULE_NAMES, ValidationError, clean_modules, clean_start_page
from .artists import SourceUnavailableError
from .catalog_queries import artists
from .http_media import twins
from .mcp_errors import ToolError, error
from .mcp_ledger_reads import page, pick
from .operation_refs import fields

ACTIONS = {
    'set_favorite': '设置喜欢', 'create_group': '创建展示组', 'update_group': '修改展示组', 'delete_group': '删除展示组',
    'set_modules': '调整功能模块', 'bind_artist': '确认艺人身份', 'link_work': '关联作品', 'unlink_work': '取消作品关联',
    'retry_shop_icon': '重找店铺图标', 'set_accessories': '修改 3D 配件', 'set_disc_calibration': '校准 3D 盘面'}


def online(fn, *args, **kw):
    try:
        return fn(*args, **kw)
    except SourceUnavailableError as exc:
        raise ToolError(error('catalog_unavailable', str(exc))) from None


def _meta(store, key, default):
    with closing(store.connect()) as db:
        return store.meta_get(db, key) or default


def settings(_h, svc, a):
    fields(a, [])
    store = svc.store
    return dict(modules=_meta(store, 'modules-v1', {k: k != 'showcase' for k in MODULE_NAMES}),
                startPage=_meta(store, 'start-page-v1', 'domestic'),
                showcase=_meta(store, 'showcase-groups-v1', dict(revision=0, groups=[])),
                favorites=sorted(store.album_favorites()['favorites']))


def artist(_h, svc, a):
    fields(a, ['artist', 'view'], ['offset'])
    service, name = artists(svc), a['artist']
    if a['view'] == 'candidates':
        return dict(candidates=online(service.candidates, name))
    if a['view'] == 'works':
        return online(service.catalog, name, a.get('offset', 0))
    if a['view'] == 'check':
        return online(service.check_releases, name)
    return online(service.profile, name)


def twin_list(_h, svc, a):
    jobs = twins(svc).index()['jobs']
    rows = []
    for rid, job in jobs.items():
        if a.get('id', rid) != rid:
            continue
        row = dict(recordId=rid, twinId=job['id'], status=job['status'])
        if 'id' in a:
            entity = job.get('entity') or {}
            row.update(components=entity.get('components', []), surfaces=entity.get('surfaces', {}), candidates=job.get('candidates', []))
        rows.append(row)
    return page(rows, a)


def command(svc, a):
    op, store = a['action'], svc.store
    args = {k: v for k, v in a.items() if k != 'action'}
    method, data, preview = BUILD[op](svc, store, args)
    return method, data, {}, dict(preview, action=ACTIONS[op])


def _record(store, rid):
    with closing(store.connect()) as db:
        return store.get(db, 'records', rid)


def _favorite(_svc, store, a):
    fields(a, ['recordId', 'liked'])
    return 'set_album_favorite', a, dict(targets=[pick(_record(store, a['recordId']), 'artist title')], after=pick(a, 'liked'))


def _named(row):
    """预览里 name 通用标签是「客户」，这里换成「名称」。"""
    return {'名称' if k == 'name' else k: v for k, v in row.items()}


def _group(op):
    def build(_svc, store, a):
        need = {'create': ['name', 'recordIds'], 'update': ['groupId'], 'delete': ['groupId']}[op]
        fields(a, ['revision', *need], ['name', 'recordIds'] if op == 'update' else [])
        store.require_module('showcase')
        doc = _meta(store, 'showcase-groups-v1', dict(revision=0, groups=[]))
        if doc['revision'] != a['revision']:
            raise ConflictError('展示组已变更，请重新读取')
        data = dict(action=op, expectedRevision=a['revision'])
        old = {}
        if op != 'create':
            old = next((g for g in doc['groups'] if g['id'] == a['groupId']), None)
            if old is None:
                raise ValidationError('展示组不存在')
            data['id'] = old['id']
        if op != 'delete':
            data.update(name=a.get('name', old.get('name')), recordIds=a.get('recordIds', old.get('recordIds')))
        return 'change_showcase_groups', data, dict(targets=[_named(old)] if old else [], after=_named(pick(data, 'name recordIds')))
    return build


def _modules(_svc, store, a):
    fields(a, [], ['modules', 'startPage'])
    if not a:
        raise ValidationError('请提供要修改的模块或首页')
    before = _meta(store, 'modules-v1', {k: k != 'showcase' for k in MODULE_NAMES})
    enabled = clean_modules({**{k: False for k in MODULE_NAMES}, **before, **a.get('modules', {})})
    start = clean_start_page(a['startPage']) if 'startPage' in a else None
    return (lambda svc, _: svc.store.set_modules(enabled, start)), a, dict(before=before, after=dict(enabled, **pick(a, 'startPage')))


def _bind(svc, store, a):
    fields(a, ['artist', 'artistMbid'])
    name, source = online(artists(svc).identify, a['artist'], a['artistMbid'])
    old = (_meta(store, 'artist-identities-v1', {}).get(name) or {}).get('artistMbid')
    return (lambda svc, _: svc.store.bind_artist_identity(name, a['artistMbid'], source, 'manual', old)), a, \
        dict(targets=[dict(artist=name)], before=dict(artistMbid=old), after=dict(名称=source, artistMbid=a['artistMbid']))


def _linked(store, rid):
    return (_meta(store, 'record-work-links-v1', {}).get(rid) or {}).get('releaseGroupMbid')


def _link(svc, store, a):
    fields(a, ['recordId', 'releaseGroupMbid'], ['artist'])
    record, old = _record(store, a['recordId']), _linked(store, a['recordId'])
    mbid = online(artists(svc).check_work, a.get('artist', record['artist']), a['releaseGroupMbid'])
    return (lambda svc, _: svc.store.link_record_work(record['id'], mbid, a['releaseGroupMbid'], old, record['artist'], record['title'])), \
        a, dict(targets=[pick(record, 'artist title')], before=dict(releaseGroupMbid=old), after=pick(a, 'releaseGroupMbid'))


def _unlink(_svc, store, a):
    fields(a, ['recordId'])
    record, old = _record(store, a['recordId']), _linked(store, a['recordId'])
    if not old:
        raise ValidationError('这张副本没有关联作品')
    return (lambda svc, _: svc.store.unlink_record_work(record['id'], old)), a, \
        dict(targets=[pick(record, 'artist title')], before=dict(releaseGroupMbid=old))


def _shop(svc, store, a):
    from .shop_brands import normalize
    fields(a, ['name'])
    if not svc.shops:
        raise ValidationError('商家图标服务不可用')
    with closing(store.connect()) as db:
        if not any(normalize(r.get('location', '')) == normalize(a['name']) for r in store.rows(db, 'records')):
            raise ValidationError('请先保存该购买渠道')
    return (lambda svc, _: dict(ok=bool(svc.shops.schedule(a['name'], retry=True)))), a, dict(targets=[_named(a)])


def _twin(svc, a):
    job = next(((rid, j) for rid, j in twins(svc).index()['jobs'].items() if j['id'] == a['twinId']), None)
    if job is None:
        raise ValidationError('3D 实体不存在，请重新读取')
    return pick(_record(svc.store, job[0]), 'artist title')


def _accessories(svc, _store, a):
    fields(a, ['twinId', 'components'])
    data = dict(id=a['twinId'], components=a['components'])
    return (lambda svc, data: twins(svc).update_accessories(data)), data, dict(targets=[_twin(svc, a)], after=a)


def _calibration(svc, _store, a):
    fields(a, ['twinId', 'role'], ['calibration'])   # 不传 calibration 即恢复默认
    data = dict(id=a['twinId'], role=a['role'], calibration=a.get('calibration'))

    def save(svc, data):
        if getattr(svc, 'plugins', None):
            svc.plugins.service()   # 引擎未安装或不兼容时先报错，与界面接口一致
        return svc.store.set_twin_disc_calibration(data)
    return save, data, dict(targets=[_twin(svc, a)], after=a)


BUILD = {'set_favorite': _favorite, 'create_group': _group('create'), 'update_group': _group('update'), 'delete_group': _group('delete'),
         'set_modules': _modules, 'bind_artist': _bind, 'link_work': _link, 'unlink_work': _unlink, 'retry_shop_icon': _shop,
         'set_accessories': _accessories, 'set_disc_calibration': _calibration}
