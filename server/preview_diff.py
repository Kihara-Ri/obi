"""核版预览给 Agent 的精简版：只留有变化的字段。本人审批时看到的仍是完整内容。"""
IDENTITY = ('releaseDate', 'country', 'catalogNumber', 'label', 'edition', 'barcode')
TRACKS = ('tracklist', 'media')


def _changed(before, after, keep=()):
    """缺少和空串视为相同；改后没有的字段写成空串，表示会被清空。"""
    keys = [k for k in {**before, **after} if k in keep or (before.get(k) or '') != (after.get(k) or '')]
    return ({k: before[k] for k in keys if before.get(k)}, {k: after.get(k) or '' for k in keys})


def _count(info):
    return len(info.get('tracklist') or []) or sum(len(d.get('tracks') or []) for d in info.get('media') or [])


def edition(preview, changes):
    old, new = preview['before'], preview['after']
    before, after = _changed({k: old.get(k) for k in new if k != 'releaseInfo'},
                             {k: v for k, v in new.items() if k != 'releaseInfo'})
    if 'releaseInfo' in new:
        was, now = old.get('releaseInfo') or {}, new['releaseInfo']
        # 换绑发行版时，即使识别字段没变也列出来，确认卡片要靠它们认出是哪一版
        left, right = _changed(was, now, IDENTITY if 'candidate' in changes else ())
        if any(right.pop(k, None) is not None for k in TRACKS):   # 完整曲目见 get_edition，这里只给曲数
            left, right = ({**{k: v for k, v in side.items() if k not in TRACKS}, 'trackCount': _count(info)}
                           for side, info in ((left, was), (right, now)))
        if right:
            before['releaseInfo'], after['releaseInfo'] = left, right
    # 本次依据已在 input 里，历史依据用 inspect_copies 查看
    return dict(targets=preview['targets'], before=before, after=after, coverChanged=preview['coverChanged'])
