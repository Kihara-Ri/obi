"""Versioned human-facing MCP presentation; never changes the business payload."""
VERSION = 1
KEY = 'obi/presentation'
GUIDE = ('对话展示 MCP 结果时，优先逐字显示第二段 JSON 的 presentation.text（固定中文版式），'
         '然后原样显示 receipt.line。不要改标题、标签、顺序、图标，不重复转述。'
         '用户要求其他语言或详细分析时另列补充；分页详情、外部查货与具体建议另列，不混入回执。'
         '没有 presentation 时沿用 summary 和回执，不编造。')
WANTED_STATUS = {'wanted': '待找', 'found': '已找到', 'delivered': '已交付'}
COPY_STATUS = {'held': '在库', 'in_transit': '在途', 'sale_pending': '售出中', 'resold': '已卖出', 'removed': '已移除'}
LIMIT = 10


def value(raw):
    if raw is None or raw == '':
        return '未提供'
    if isinstance(raw, bool):
        return '是' if raw else '否'
    return ' '.join(str(raw).split()) if isinstance(raw, (str, int)) else '未提供'


def label(name, raw):
    return f'{name}：{value(raw)}'


def name(row):
    return f"《{value(row.get('title'))}》 {value(row.get('artist'))}"


def wanted_row(row):
    owner = row.get('owner') or {}
    kind = '自己' if owner.get('kind') == 'mine' else value(owner.get('name'))
    requirement = row.get('requirement') or '不限版本'
    return '｜'.join((name(row), label('归属', kind), label('状态', WANTED_STATUS.get(row.get('status'))),
                     label('版本要求', requirement)))


def copy_row(row):
    return '｜'.join((name(row), label('状态', COPY_STATUS.get(row.get('status'), row.get('status'))),
                     label('编号', row.get('catalogNumber')), label('条码', row.get('barcode'))))


def inventory_row(row):
    return '｜'.join((name(row), label('编号', row.get('catalogNumber')), label('已上架', row.get('listed')),
                     label('照片', row.get('photoCount')), label('有文案', row.get('hasSalesCopy'))))


def album_row(row):
    return '｜'.join((name(row), label('副本', row.get('copies'))))


def rows(result, key, render, title):
    entries = result.get(key)
    if not isinstance(entries, list):
        return []
    lines = [label(title, len(entries))]
    lines.extend(f'{i}. {render(r)}' for i, r in enumerate(entries[:LIMIT], 1) if isinstance(r, dict))
    if len(entries) > LIMIT:
        lines.append(f'本摘要仅展示前 {LIMIT} 项，其余见业务明细。')
    return lines


def body(receipt, result, summary):
    tool = receipt['tool']
    if 'code' in result:
        return [label('原因', result.get('message')), label('后续', result.get('hint'))]
    if tool == 'list_wanted':
        return [label('总数', result.get('total')), *rows(result, 'items', wanted_row, '本次返回')]
    if tool == 'prepare_wanted':
        return [*rows(result, 'adding', name, '待新增'), label('已存在', len(result.get('existing') or [])),
                '说明：仅预览，尚未写入。']
    if tool == 'add_wanted':
        follow = result.get('coverFollowUp') or {}
        return [*rows(result, 'added', wanted_row, '新增'), *rows(result, 'existing', wanted_row, '已存在'),
                label('封面待查', len(follow.get('items') or []))]
    if tool == 'update_wanted_status' and isinstance(result.get('item'), dict):
        return [wanted_row(result['item'])]
    if tool == 'list_domestic_inventory':
        lines = [label(k, result.get(v)) for k, v in
                 (('国内库存', 'total'), ('未上架', 'unlistedCopies'), ('有照片', 'withPhotos'),
                  ('未上架且有照片', 'unlistedWithPhotos'))]
        sync = result.get('xianyuSync') or {}
        lines.append(label('最近完整同步', sync.get('lastCompleteAt') or '未记录'))
        lines.extend(rows(result, 'copies', inventory_row, '本次返回'))
        lines.append(label('后续页', bool(result.get('nextCursor'))))
        return lines
    if tool in ('find_copies', 'find_purchases', 'list_cd_albums'):
        key, render = ('albums', album_row) if tool == 'list_cd_albums' else ('copies', copy_row)
        return [label('总数', result.get('total')), *rows(result, key, render, '本次返回'),
                label('后续页', bool(result.get('nextCursor')))]
    summary = summary or {}
    return [label('对象', summary.get('subject')),
            *[label(f['label'], f['value']) for f in summary.get('fields', [])],
            label('说明', summary.get('note') or receipt.get('reason') or '见业务明细')]


def build(receipt, result, summary):
    """Stable text for identical business results; volatile receipt timing/id intentionally excluded."""
    lines = [f"Obi MCP｜{receipt['action']}", label('状态', receipt['outcome']),
             *body(receipt, result, summary)]
    if receipt.get('persisted') is False:
        lines.append('核验：审计未保存，请回读。')
    return {'version': VERSION, 'language': 'zh-CN', 'text': '\n'.join(lines)}
