"""给人看的调用摘要：哪张唱片、关键结果。只随本次响应返回，不写进活动记录（那里不存专辑名）。"""
from contextlib import closing

SHOWN = 3
LISTS = ('items', 'copies', 'albums', 'candidates', 'purchases', 'orders')
MEDIUM = {'cd': 'CD', 'vinyl': '黑胶'}
READS = {'listing:read', 'edition:write', 'ledger:read', 'inventory:read', 'collection:read'}


def _name(row):
    title, artist = row.get('title'), row.get('artist')
    if not isinstance(title, str) or not title:
        return ''
    return f'《{title}》' + (f' {artist}' if isinstance(artist, str) and artist else '')


def _names(rows, total=None):
    """同名多份只列一次；余下的用总数交代。"""
    found = list(dict.fromkeys(filter(None, (_name(r) for r in rows if isinstance(r, dict)))))
    count = total if type(total) is int else len(rows)
    text = '、'.join(found[:SHOWN])
    return text + (f' 等 {count} 项' if text and count > min(len(found), SHOWN) else '')


def _saved(svc, scopes, args, target, result):
    """提交回执只有副本编号，按编号取名字。限已能读副本资料的连接。"""
    if not READS & set(scopes):
        return []
    ids = result.get('ids') or [r.get('id') for r in target.get('items') or [target]]
    ids = [i for i in ids if isinstance(i, str)] or [args.get('id') or result.get('id')]
    with closing(svc.store.connect()) as db:
        found = []
        for rid in ids[:SHOWN + 1]:
            row = db.execute("SELECT json_extract(data,'$.title') title, json_extract(data,'$.artist') artist "
                             'FROM records WHERE id=?', (rid,)).fetchone()
            found.append(dict(row) if row else {})
    return found + [{}] * (len(ids) - len(found))


def _package(result):
    album, copy = result['facts']['album'], result['facts']['copy']
    draft = result.get('salesCopy')
    version = (copy.get('pressing') or '') + MEDIUM.get(copy.get('medium'), '')
    fields = [('版本', '，'.join(filter(None, (version, copy.get('obi'))))),
              ('照片', f"{result['photoCount']} 张" if result.get('photoCount') else '还没有'),
              ('文案', '还没写' if not draft else '需要复核' if draft['needsReview'] else '已写好'),
              ('上架', '已上架' if result.get('listed') else '未上架')]
    return _name(album), [dict(label=k, value=v) for k, v in fields if v]


SHIPPING = {'free': '包邮', 'actual': '按实际运费', 'pickup': '自提'}


def _listing(result):
    price, shipping = result['price']['value'], result['shipping']['value']
    post = shipping and (SHIPPING.get(shipping['mode']) or f"{shipping['amount']} 元")
    fields = [('定价', price and f'{price} 元'), ('运费', post), ('所在地', result['location']['value']),
              ('照片', f"{result['photoCount']} 张")]
    return [dict(label=k, value=v or '未定') for k, v in fields], \
        '资料已备齐' if result['ready'] else '；'.join(m['message'] for m in result['missing'])


def _on_sale(result):
    counts = [('看到在售', result['seen']), ('更新价格', len(result['priceChanges'])), ('Obi 没登记', len(result['unregistered'])),
              ('疑似重复', sum(r['duplicate'] for r in result['unregistered'])), ('待核对', len(result['needsReview']))]
    return [dict(label=k, value=f'{n} 件') for k, n in counts], \
        '在售列表已看完整' if result['complete'] else '列表没看完整，没看到的不下结论'


def build(h, svc, args, result, error):
    """subject 是唱片；fields 是分栏显示的要点；note 是一句补充，失败时是原因。"""
    subject, fields, note = '', [], ''
    preview = result.get('preview')
    if error:
        note = result.get('message')
        note = note if isinstance(note, str) else ''
    elif 'facts' in result and 'photoRevision' in result:
        subject, fields = _package(result)
    elif 'ready' in result and 'missing' in result:
        subject = _name(result)
        fields, note = _listing(result)
    elif 'unregistered' in result and 'priceChanges' in result:
        fields, note = _on_sale(result)
    elif isinstance(preview, dict):
        subject, note = _names(preview.get('targets') or []), '只是预览，还没写入'
    elif result.get('committed') is True:
        subject = _names(_saved(svc, h.mcp_caller[1], args, h.target, result))
        if 'needsReview' in result:
            note = '已保存，需要复核' if result['needsReview'] else '已保存，内容核对无误'
    else:
        rows = next((result[k] for k in LISTS if isinstance(result.get(k), list)), None)
        if rows is None:
            subject = _name(result)
        else:
            total = result.get('total')
            total = total if type(total) is int else len(rows)
            subject, note = _names(rows, total), f'共 {total} 项' if total else '没有找到'
    return dict(subject=subject, fields=fields, note=note) if subject or note else None
