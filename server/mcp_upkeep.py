"""副本资料与照片、客户委托、收藏整理的 MCP 工具定义。规则在 mcp_stock / mcp_customers / mcp_collection。"""
from domain import MODULE_NAMES, VINYL_CHOICES
from . import mcp_collection as collection, mcp_customers as customers, mcp_ledger_reads as reads, mcp_uploads as uploads
from .mcp_schemas import WRITE, obj, out

S, I, B = {'type': 'string'}, {'type': 'integer'}, {'type': 'boolean'}
MONEY = dict(S, pattern=r'^\d+(\.\d{1,2})?$')
OPEN = {'type': 'object', 'additionalProperties': True}
DUE = dict(S, minLength=0, description='YYYY-MM-DD，空串清除')


def text(limit):
    return dict(S, maxLength=limit, minLength=0)


PHOTO = dict(obj(dict(keep=I, upload=dict(S, pattern='[0-9a-f]{32}'))), description='keep 是现有照片序号（从 0 起），upload 是暂存编号，二选一')
VINYL = obj({**{k: dict(S, enum=list(v)) for k, v in VINYL_CHOICES.items()}, 'color': text(40)})
DETAILS = obj(dict(id=S, revision=I, note=text(50000), noteAlbum=text(50000), storage=text(500), vinyl=VINYL, packaging=OPEN,
                   photos=dict(type='array', items=PHOTO, minItems=0, maxItems=50)), ['id', 'revision'])
CUSTOMER = obj(dict(action=dict(S, enum=list(customers.LABELS)), revision=I, name=S, personId=S, orderId=S, itemId=S, deposit=MONEY,
                    due=DUE, note=text(500), artist=text(200), title=text(200), requirement=text(200)), ['revision'])
COLLECTION = obj(dict(
    action=dict(S, enum=list(collection.ACTIONS)), revision=I, recordId=S, liked=B, groupId=S, name=S,
    recordIds=dict(type='array', items=S, minItems=0, maxItems=10000), modules=obj(dict.fromkeys(MODULE_NAMES, B)),
    startPage=dict(S, enum=['domestic', 'gallery']), artist=S, artistMbid=S, releaseGroupMbid=S, twinId=S,
    components=dict(type='array', items=OPEN, minItems=0), role=dict(S, enum=['disc', 'disc2', 'disc3', 'disc4']), calibration=OPEN), ['action'])
PAGING = '每页40条，nextOffset 非空时作为 offset 继续翻页。'
STOCK, PEOPLE, LIBRARY = ('stock:write', 'ledger:read'), ('customer:write', 'reserve:read'), 'library:write'


def tools(tool, read, write):
    return [
        tool('start_photo_upload', '准备上传实物照片', STOCK,
             '每张照片返回一个 upload 编号和限时 url。把图片原始字节 POST 到 url，Content-Type 用 application/octet-stream（如 curl --data-binary @图片）。'
             '支持 JPG、PNG、WebP，单张 8 MB。上传只进暂存区，再用 manage_copy_details 的 photos 入库。不能上传本地文件时请用户在 Obi 里添加，不要把图片转成文字传。',
             obj(dict(count=dict(I, minimum=1, maximum=9))),
             out(dict(uploads={'type': 'array'}, method=S, contentType=S, maxBytes=I, expiresAt=I), ['uploads', 'expiresAt']),
             uploads.start, {**WRITE, 'idempotentHint': False}),
        write('manage_copy_details', '改副本笔记、位置与照片', STOCK,
              '先用 inspect_copies 按 id 取 revision、现有内容和 photoCount。只填要改的字段，空串清除。noteAlbum 会同步到同一专辑的所有副本。'
              'photos 是保存后的完整顺序，没列出的照片会删除，且删除后无法撤销。vinyl 只用于黑胶，传完整规格。packaging 是包装贴图结构，整体替换。',
              DETAILS),
        read('customer_orders', '客户委托与定金', PEOPLE, '按称呼查客户、委托、定金及交付。' + PAGING, obj(dict(q=S, offset=I)), reads.customers),
        write('manage_customer', '管理客户、委托与定金', PEOPLE,
              '用 customer_orders 的 revision。不带 action：新增客户只给 name；定金用 personId、orderId、itemId、deposit，须用户明确指定。'
              'edit_person 改 name、note；edit_order 改 due、note；edit_item 改 artist、title、requirement、note。'
              'delete_person、delete_order、delete_item 删除后无法撤销，有交付记录的不能删。自己想要的专辑 personId 用 me。新增专辑仍走 prepare_wanted。',
              CUSTOMER),
        read('get_collection_settings', '读展示组、喜欢与功能模块', LIBRARY, '返回展示组及其 revision、喜欢的副本、功能模块和首页。', obj({}),
             collection.settings, out(dict(modules={'type': 'object'}, startPage=S, showcase={'type': 'object'}, favorites={'type': 'array'}))),
        read('get_artist', '查艺人身份与作品', LIBRARY,
             'view：profile 看当前身份、收藏和作品关联；candidates 按名称查候选；works 分页看作品目录；check 按已确认的发行版核对作品归属。artist 用账本里的艺人名。',
             obj(dict(artist=S, view=dict(S, enum=['profile', 'candidates', 'works', 'check']), offset=I), ['artist', 'view']),
             collection.artist, {'type': 'object'}),
        read('list_twins', '查 3D 实体', LIBRARY, '指定 id（副本编号）取配件、盘面和可选来源。' + PAGING, obj(dict(id=S, offset=I)), collection.twin_list),
        write('manage_collection', '整理收藏、艺人与设置', LIBRARY,
              'set_favorite 用 recordId、liked。create_group、update_group、delete_group 用 revision、groupId、name、recordIds（完整顺序）。'
              'set_modules 只填要改的 modules 和 startPage，须用户明确要求。bind_artist 用 artist、artistMbid；link_work 用 recordId、releaseGroupMbid，编号取自 get_artist；unlink_work 用 recordId。'
              'retry_shop_icon 用 name。3D：set_accessories 用 twinId 和完整 components，set_disc_calibration 用 twinId、role、calibration，不传即恢复默认。',
              COLLECTION),
    ]
