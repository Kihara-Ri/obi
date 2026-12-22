"""库存状态、手动上架与买入信息：和界面里的按钮走同一批 storage 命令，含全部撤销。"""
from contextlib import closing

from domain import ConflictError, ValidationError, clean_record
from . import purchase_drafts
from .mcp_ledger_reads import page, pick
from .operation_refs import fields
from .record_requirements import check_save

MOVES = {'to_overseas': '调回海外', 'undo_to_overseas': '撤销调回海外', 'to_domestic': '标为国内库存',
         'undo_to_domestic': '撤销标为国内', 'unlist': '取消上架', 'delete': '移到回收站', 'restore': '从回收站恢复'}
LISTING = {'list': '标记上架', 'edit_listing': '改上架信息'}
MONEY = ('price', 'currency', 'date', 'fees', 'buyPostage', 'coupon')
DETAILS = ('note', 'noteAlbum', 'storage', 'vinyl', 'packaging')
EDITS = (*MONEY, 'location', 'actual', 'askPrice')


def copies(store, a):
    action = a['action']
    listing = action in LISTING
    fields(a, ['action', 'ids'], ['channel', 'urls'] if listing else [])
    with closing(store.connect()) as db:
        rows = [store.get(db, 'records', i) for i in a['ids']]
    targets = [pick(r, 'id revision title artist label status listed listingChannel listingUrl') for r in rows]
    preview = dict(action=(LISTING if listing else MOVES)[action], targets=targets)
    if not listing:
        return 'bulk', dict(action=action, ids=a['ids']), {}, preview
    urls = a.get('urls', {})
    if urls.keys() - set(a['ids']):
        raise ValidationError('urls 只能填写 ids 里的副本')
    if action == 'edit_listing' and 'channel' not in a and not urls:
        raise ValidationError('请提供要修改的平台或链接')
    entries = [dict(id=r['id'], revision=r['revision'], channel=a.get('channel', r.get('listingChannel') or ''),
                    url=urls.get(r['id'], r.get('listingUrl') or '')) for r in rows]
    return 'save_listing_details', dict(mode='list' if action == 'list' else 'edit', entries=entries), {}, dict(preview, after=entries)


def purchase(store, a):
    store.require_module('acquisition')
    if a['action'] == 'discard_draft':
        fields(a, ['action', 'draftId'])
        draft = next((d for d in _drafts(store) if d['id'] == a['draftId']), None)
        if draft is None:
            raise ValidationError('这张买入草稿已经入账或被丢弃')
        return _discard, dict(id=draft['id']), {}, dict(action='丢弃买入草稿', targets=[draft])
    fields(a, ['action', 'id', 'revision'], EDITS)
    patch = {k: v for k, v in a.items() if k != 'action'}
    if len(patch) == 2:
        raise ValidationError('请提供要修改的字段')
    with closing(store.connect()) as db:
        old = store.get(db, 'records', a['id'])
        modules = store.meta_get(db, 'modules-v1')
    if old['revision'] != a['revision'] or old['status'] == 'trash':
        raise ConflictError('副本已变更，请重新核对')
    check_save(patch, old, modules)
    clean = clean_record({**old, **patch})
    # 与买入表单一致：金额、币种或日期变了，原先登记的实际人民币支出不再对应，清空后按当日汇率重算。
    if 'actual' not in patch and any(clean.get(k) != old.get(k) and (clean.get(k), old.get(k)) != ('0.00', None)
                                     for k in MONEY if k != 'fees'):
        patch['actual'] = ''
    return 'save', patch, {}, dict(action='改买入信息', targets=[pick(old, 'artist title label status')],
                                   before={k: old.get(k, '') for k in patch if k not in ('id', 'revision')},
                                   after={k: v for k, v in patch.items() if k not in ('id', 'revision')})


def details(store, a):
    """笔记、存放位置、黑胶规格、包装贴图与照片；等同编辑表单的保存。"""
    fields(a, ['id', 'revision'], ['photos', *DETAILS])
    if len(a) == 2:
        raise ValidationError('请提供要修改的字段')
    with closing(store.connect()) as db:
        old = store.get(db, 'records', a['id'])
    if old['revision'] != a['revision'] or old['status'] == 'trash':
        raise ConflictError('副本已变更，请重新核对')
    patch = dict(a)
    if 'photos' in a:
        for entry in a['photos']:
            if len(entry) != 1:
                raise ValidationError('每张照片只填 keep 或 upload 之一')
        patch['photos'] = [e['keep'] if 'keep' in e else {'upload': e['upload']} for e in a['photos']]
        kept = [e for e in patch['photos'] if type(e) is int]
        if len(set(kept)) != len(kept):
            raise ValidationError('原有照片不能重复')
        store.prepare_photos(a['id'], patch['photos'])   # 提前核对序号、暂存与张数，不写文件
    check_save(patch, old, None, metadata_only=True)
    clean_record({**old, **{k: v for k, v in patch.items() if k != 'photos'}})
    changed = {k: v for k, v in a.items() if k not in ('id', 'revision')}
    if 'photos' in a:   # 序号对人没有意义，写明结果；删除无法撤销
        added = len(a['photos']) - len(kept)
        changed['photos'] = f"保存后 {len(a['photos'])} 张，新增 {added} 张，删除 {old.get('photoCount', 0) - len(kept)} 张"
    return 'save', patch, dict(metadata_only=True), dict(
        action='改副本资料', targets=[pick(old, 'artist title label status photoCount')],
        before={k: old.get(k, '') for k in changed if k != 'photos'}, after=changed)


def _discard(svc, data):
    return dict(purchase_drafts.discard(svc.store, data['id']), id=data['id'])


def _drafts(store):
    with closing(store.connect()) as db:
        return purchase_drafts.pending(store, db)


def drafts(_h, svc, a):
    return page(_drafts(svc.store), a)
