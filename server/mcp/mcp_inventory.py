"""库存与副本 MCP 工具。"""
from server import agent_reads
from server.catalog.cd_catalog import album_list
from server.inventory.collection_api import find_purchases
from server.inventory.domestic_inventory import SCOPE as INVENTORY_SCOPE, inventory_page
from .mcp_errors import ToolError, error
from .mcp_paging import COPY_FIELDS, PAGING, paged
from .mcp_schemas import ALBUMS, BY, COPIES, CORRECTED, CURSOR, INVENTORY, READ, WRITE, obj
from server.auth.oauth_protocol import CORRECTION_SCOPE
from domain import ConflictError, ValidationError


def correct_record_metadata(_h, svc, args):
    try:
        saved, _ = svc.store.correct_record_metadata(args)
    except ConflictError as e:
        current = agent_reads.current_copy(svc, args.get('id')) if isinstance(args.get('id'), str) else None
        if current is None:
            raise
        raise ToolError(error('stale_revision', f'冲突：{e}', current=current)) from None
    return saved


def inventory(h, svc, args):
    if args.get('summaryOnly') and ('cursor' in args or 'offset' in args):
        raise ValidationError('汇总不接受翻页参数')

    def read(service, params):
        return inventory_page(service, params, scopes=h.mcp_caller[1])

    return paged('list_domestic_inventory', 'copies', read)(h, svc, args)


def tools(tool):
    return [
        tool('list_cd_albums', '读取全库 CD 目录', 'collection:list',
             '按艺人、专辑名排序列出未移入回收站的 CD 专辑及其作品编号、名称、版次识别码与副本数，含无买价及已售唱片。'
             '每页 200 张；totalCopies 是全库副本数。' + PAGING,
             obj({'cursor': CURSOR}), ALBUMS,
             paged('list_cd_albums', 'albums', album_list, page=200), READ),
        tool('list_domestic_inventory', '列出国内实物库存', INVENTORY_SCOPE,
             '按副本分页读取国内实物、发行编号、格式、照片数量及 Obi 上架标记。上架标记来自账本，直接看 xianyuSync 判断同步时效，null 表示交易模块关闭。'
             '可按 medium、label（运输批次编号）、hasSalesCopy 筛选，如找还没写文案的黑胶。筛选后各项统计只算符合条件的副本，翻页时带上相同筛选。'
             '每页 200 件，只问数量用 summaryOnly=true。另给未上架数、有照片数和未上架有照片数。' + COPY_FIELDS + PAGING,
             obj({'cursor': CURSOR, 'summaryOnly': {'type':'boolean', 'description':'仅取国内统计和同步时效，copies 为空'},
                  'medium': {'type': 'string', 'enum': ['cd', 'vinyl', 'other']},
                  'label': {'type': 'string', 'minLength': 1, 'description': '运输批次编号，须完全一致'},
                  'hasSalesCopy': {'type': 'boolean', 'description': '是否已保存上架文案'}}),
             INVENTORY, inventory, READ),
        tool('find_copies', '查副本当前资料', CORRECTION_SCOPE,
             '更正前定位副本：按 id，或按艺人/专辑名、唱片编号、条码查，返回 id、revision、当前专辑名与唱片编号、条码、介质和'
             '状态。含回收站里的副本（排在最后）。label 为运输批次编号，未编号为 null。不含金额。每页 20 条。' + COPY_FIELDS + PAGING,
             obj({'id': {'type': 'string', 'minLength': 1}, 'q': {'type': 'string', 'minLength': 1, 'maxLength': 200},
                  'by': BY, 'cursor': CURSOR}), COPIES,
             paged('find_copies', 'copies', agent_reads.find_copies), READ),
        tool('correct_record_metadata', '更正副本标题和版号', CORRECTION_SCOPE,
             '仅更正一件已确认的实物副本，保留原发行版关联、其他资料、照片与库存、上架及交易状态。'
             '用该副本的当前 id 与 revision，title 和 catalogNumber 至少提供一项；空 catalogNumber 清除编号。'
             '先用 find_copies 取 id 与 revision。版本已变时返回 code=stale_revision 和副本现状（current），核对后用新 revision 重试。',
             obj({'id': {'type': 'string', 'minLength': 1}, 'revision': {'type': 'integer', 'minimum': 1},
                  'title': {'type': 'string', 'minLength': 1, 'maxLength': 500},
                  'catalogNumber': {'type': 'string', 'maxLength': 5000}}, ['id', 'revision']), CORRECTED,
             correct_record_metadata, {**WRITE, 'idempotentHint': False}, lock=True),
        tool('find_purchases', '查已购唱片', 'collection:read',
             '买之前查是否已经有：按艺人/专辑名、唱片编号或条码查有买入依据的副本。status 为 held（在库）或 '
             'in_transit（在途）说明已有；sale_pending、resold、removed 是买过但已卖出或移除。不含金额。每页 20 条。'
             + COPY_FIELDS + PAGING,
             obj({'q': {'type': 'string', 'minLength': 1, 'maxLength': 200}, 'by': BY,
                  'status': {'type': 'string', 'enum': ['held', 'in_transit', 'sale_pending', 'resold', 'removed']},
                  'cursor': CURSOR}, ['q']), COPIES,
             paged('find_purchases', 'copies', lambda svc, args: find_purchases(svc, args, identity=True)), READ),
    ]
