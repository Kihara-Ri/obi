"""Read-only option cards. Choices refer to the displayed order and never authorize ledger writes."""
import secrets

from domain import ValidationError
from .mcp_apps import CARD
from .mcp_schemas import READ, obj, out
from .operation_refs import fields

NATIVE = ('凡需用户做选择，用客户端原生选项框（如 request_user_input_async 或 request_user_input）提供可点击的具体选项，'
          '不要让用户打字、回复编号或重复已说明的决定。选项不足时分页。取消、未选或超时均不操作。')
GUIDE = ('找专辑、登记委托时默认只找作品，不主动问要哪一版，也不问是否不限版本。'
         '作品不明确时，show_choices 只传 albums（作品候选引用），不要自编版本选项。'
         '用户明确限定版本时才按其条件筛选。只有到货核版或用户主动要求核版时才比对版次。'
         '需要用户决定时优先显示点选卡片。委托归属和找到具体商品用专用卡片，其他问题（'
         '副本、包裹、下一步等）用 show_choices。按真实候选顺序提供易区分的选项，不把推测列成事实。'
         '到货后证据不足时可提供“补图核对”“暂不填写”等选项。展示后停止，等实际选择，不能把工具结果当成回答。没有卡片时用客户端原生选择框。'
         '不让用户打字或回复编号。已明确的意图不重复询问，取消或未选不操作。')
TEXT = {'type': 'string', 'minLength': 1, 'maxLength': 100}
OPTION = obj({'label': TEXT, 'detail': dict(TEXT, maxLength=240)}, ['label'])
FORM = obj({'question': TEXT, 'options': {'type':'array','items':OPTION,'minItems':1,'maxItems':20},
            'multiple': {'type':'boolean','default':False},
            'albums': {'type':'array','items':TEXT,'minItems':1,'maxItems':20,
                       'description':'仅传作品候选引用，按返回的 options 对应 candidate。继续找不写入。'}})
UI = {'ui': {'resourceUri': CARD}}


def clean(value, limit=100):
    if not isinstance(value, str) or not value.strip() or len(value)>limit:
        raise ValidationError('请提供简短、非空的选项文字')
    return value.strip()


def album_question(h, svc, args):
    from .wanted_catalog import selected
    fields(args, ['albums'])
    refs = args['albums']
    if 'catalog:read' not in h.mcp_caller[1] or not isinstance(refs, list) or not 1 <= len(refs) <= 20:
        raise ValidationError('需要查公开目录权限及 1–20 个作品候选')
    rows, seen = [], set()
    for ref in refs:
        album = selected(h, svc, ref)
        key = (album['artist'], album['title'], album.get('year'))
        if key in seen:
            continue
        seen.add(key)
        detail = album['artist'] + (f" · {album['year']}" if album.get('year') else '')
        rows.append(dict(label=album['title'], detail=detail, candidate=ref))
    rows.append(dict(label='都不是，继续找', action='keep_searching'))
    return dict(view='choices', question='你找的是哪张专辑？', options=rows, multiple=False,
                choiceId=secrets.token_hex(6), pending=True)


def show(_h, _svc, args):
    if 'albums' in args:
        return album_question(_h, _svc, args)
    fields(args, ['question','options'], ['multiple'])
    options, multiple = args['options'], args.get('multiple', False)
    if type(multiple) is not bool or not isinstance(options, list) or not 1 <= len(options) <= 20:
        raise ValidationError('请提供 1–20 个选项，并明确是否可多选')
    rows = []
    for option in options:
        fields(option, ['label'], ['detail'])
        row = dict(label=clean(option['label']))
        if 'detail' in option:
            row['detail'] = clean(option['detail'], 240)
        if row in rows:
            raise ValidationError('选项重复，请补上区别')
        rows.append(row)
    return dict(view='choices', question=clean(args['question']), options=rows, multiple=multiple,
                choiceId=secrets.token_hex(6), pending=True)


def register(tool):
    return tool('show_choices', '点选答案', None, GUIDE + '只传 albums 或只传 question、options 和可选的 multiple。只展示，不写账本。返回的 choiceId 与用户点选消息对应，序号从 1 开始。',
                FORM, out(dict(question=TEXT, options={'type':'array','items':out(dict(label={'type':'string'},
                          detail={'type':'string'}, candidate=TEXT, action=TEXT))}, multiple={'type':'boolean'},
                          choiceId=TEXT, pending={'type':'boolean'}, view=TEXT),
                          ['choiceId','question','options','pending']), show, READ, meta=UI)
