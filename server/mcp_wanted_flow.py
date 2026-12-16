"""Schemas, scope intersections and handlers shared by HTTP, cards and stdio."""
from . import wanted, wanted_catalog as catalog, wanted_edits as edits, wanted_plans as plans
from .mcp_schemas import READ, WRITE, obj, out
from .wanted_refs import fields

S, I, B = {'type': 'string'}, {'type': 'integer'}, {'type': 'boolean'}
REF = obj({'candidate': S}, ['candidate'])
PLAN = obj({'plan': S}, ['plan'])
QUERY = obj({'artist': S, 'title': S}, ['artist', 'title'])
EXPECTED = obj({**{k: S for k in edits.BASE}, **{k: {'type': ['string', 'null']} for k in edits.META}}, edits.BASE)
REPAIR = obj({'expected': EXPECTED, 'candidate': S, 'clear': {'type': 'array', 'items': {'enum': list(edits.TEXT)}}},
             ['expected'])
INSTRUCTIONS = ('委托只记作品。照片、侧标、JAN、编号、商品和版本信息仅供识别，不代表购买要求或备注。'
                '先 list_wanted 查重、list_wanted_targets 核对用户指定的归属。批量 resolve_albums，matched 自动采用，'
                'ambiguous 请用户选，未找到或暂不可用不写。prepare_wanted 后仅传 plan 给 add_wanted，回读核对。'
                '用户明确指定的附加字段另用 edit_wanted，手机确认前未写入。冲突先核对，不自动重试。')
EXTRA = {
    'list_wanted_targets': ('reserve:add',),
    'prepare_wanted': ('reserve:read', 'catalog:read'),
    'choose_wanted_target': ('reserve:read', 'catalog:read'),
    'add_wanted': ('reserve:read', 'catalog:read'),
    'edit_wanted': ('reserve:read',),
    'repair_wanted_metadata': ('reserve:read',),
}


def missing(tool, scopes):
    return next((s for s in (tool['scope'], *EXTRA.get(tool['name'], ())) if s not in scopes), None)


def batch(item):
    return {'type': 'array', 'items': item, 'minItems': 1, 'maxItems': 20}


def choose(h, svc, args):
    fields(args, ['candidate'])
    album = catalog.selected(h, svc, args['candidate'])
    return dict(wanted.targets(svc.store, album), candidate=args['candidate'])


def targets(h, svc, args):
    fields(args, [])
    data = wanted.targets(svc.store)
    return dict(people=data['people'], revision=data['revision'], mine={'kind': 'mine'},
                preferences=dict(match='ask' if svc.wanted_review_all else 'unique', edits=svc.wanted_allow_edits))


def tools(tool, guarded, target, ui, items):
    public = {**READ, 'openWorldHint': True}
    return [
        tool('search_albums', '搜索专辑', 'catalog:read', '只搜公开目录，结果是作品候选，用户选定后使用 candidate。',
             obj({'text': S}, ['text']), out({'candidates': {'type': 'array'}, 'status': S}, ['candidates', 'status']),
             guarded(catalog.search), public),
        tool('resolve_albums', '批量匹配作品', 'catalog:read', INSTRUCTIONS,
             obj({'items': batch(QUERY)}, ['items']), out({'results': {'type': 'array'}}, ['results']),
             guarded(catalog.resolve), public),
        tool('get_album_details', '专辑详情与版本', 'catalog:read', '仅用目录返回的 candidate。版本只供核对，不能当作委托要求。',
             obj({'candidate': S, 'medium': {'enum': ['auto', 'cd', 'vinyl']}}, ['candidate']),
             out({'album': out({}), 'versions': out({}), 'about': out({})}, ['album', 'versions', 'about']),
             guarded(catalog.detail), public),
        tool('list_wanted_targets', '列出委托归属', 'reserve:read', '列出客户和各次委托，必须按用户指定的归属选择。',
             obj({}), out({'people': {'type': 'array'}, 'revision': I}, ['people', 'revision']), guarded(targets), READ),
        tool('choose_wanted_target', '让用户选这张算谁的', 'reserve:add', '未指定归属时展示卡片，不能显示时请用户按编号选择。',
             REF, out({'view': S, 'candidate': S, 'matches': items, 'people': {'type': 'array'}, 'revision': I},
                      ['matches', 'people', 'revision', 'candidate']), guarded(choose), READ, meta=ui()),
        tool('prepare_wanted', '预览委托新增', 'reserve:add', INSTRUCTIONS,
             obj({'revision': I, 'target': target, 'candidates': batch(S)}, ['revision', 'target', 'candidates']),
             out({'plan': S, 'expiresAt': I, 'adding': {'type': 'array'}, 'existing': {'type': 'array'}},
                 ['plan', 'adding', 'existing']), guarded(plans.prepare), READ),
        tool('add_wanted', '提交已核对的委托计划', 'reserve:add', '仅传 prepare_wanted 的 plan。版本要求、备注为空，定金未定。',
             PLAN, out({'added': items, 'existing': items, 'revision': I}, ['added', 'existing', 'revision']),
             guarded(plans.add), WRITE, lock=True),
        tool('edit_wanted', '请求手机确认修改', 'reserve:edit', '仅用户明确指定才提交原文。返回确认链接，需本人登录确认后再回读。',
             obj({'expected': EXPECTED, 'revision': I, 'changes': obj({k: S for k in edits.TEXT})},
                 ['expected', 'revision', 'changes']), out({'pending': B, 'confirmationUrl': S}, ['pending', 'confirmationUrl']),
             guarded(edits.propose), {**WRITE, 'idempotentHint': False}),
        tool('repair_wanted_metadata', '原地修复委托', 'reserve:repair',
             '先以 revision 和 items 预览。仅补缺失目录字段，clear 仅清理已核对的 Agent 误填旧值。确认差异后仅传 plan。',
             obj({'revision': I, 'items': batch(REPAIR), 'dryRun': B, 'plan': S}),
             out({'changes': {'type': 'array'}, 'revision': I}, ['changes', 'revision']),
             guarded(edits.repair), {**WRITE, 'destructiveHint': True}, lock=True),
        tool('withdraw_wanted', '撤销本次新增', 'reserve:write', '只可传本次新增回执的 undo 作为 plan，修改后不可撤销。',
             PLAN, out({'withdrawn': {'type': 'array'}, 'revision': I}, ['withdrawn', 'revision']),
             guarded(plans.withdraw), {**WRITE, 'destructiveHint': True}, lock=True, meta=ui(['app'])),
    ]
