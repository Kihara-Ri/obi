"""MCP 工具的参数片段和返回格式（outputSchema）。

返回格式只约束 Agent 依赖的字段：列出的字段类型固定，未列出的字段可能出现；出错时结果是 mcp_errors 的结构。
"""
READ = {'readOnlyHint': True, 'openWorldHint': False}
WRITE = {'readOnlyHint': False, 'destructiveHint': False, 'idempotentHint': True, 'openWorldHint': False}
MONEY = {'type': 'string', 'pattern': r'^\d+(\.\d{1,2})?$', 'description': '人民币金额字符串，最多两位小数'}
DAY = {'type': 'string', 'format': 'date', 'description': 'YYYY-MM-DD'}
BY = {'type': 'string', 'enum': ['text', 'catalogNumber', 'barcode'], 'default': 'text',
      'description': 'text 按艺人与专辑名；catalogNumber 唱片编号；barcode 条码'}
CURSOR = {'type': 'string', 'description': '上一页结果里的 nextCursor；不给就从第一页开始'}
HALF_LIFE = {'type': 'integer', 'minimum': 60, 'maximum': 720, 'default': 180,
             'description': '近期加权的半衰期（天）：越小越看重最近的买卖'}
VERIFIED_AT = {'type': 'string', 'format': 'date-time', 'description': '回读核对的时间，带时区'}
CANDIDATE = {'type': 'object', 'additionalProperties': False, 'required': ['ref'], 'properties': {
    'ref': {'type': 'string', 'description': '你给这条候选起的编号，结果按它对应（如网站商品号）'},
    'catalogNumber': {'type': 'string'}, 'barcode': {'type': 'string'},
    'artist': {'type': 'string'}, 'title': {'type': 'string'},
    'format': {'type': 'string', 'description': 'CD、LP 等；不给时按介质分开返回历史'},
    'price': {'type': 'string', 'description': '网站标价（数字字符串）'},
    'currency': {'type': 'string', 'enum': ['JPY', 'CNY']},
    'shippingToWarehouse': {'type': 'string', 'description': '寄到集运仓的运费，与标价同币种'}}}


def obj(properties, required=()):
    return {'type': 'object', 'additionalProperties': False, 'properties': properties, 'required': list(required)}


def out(properties, required=()):
    return {'type': 'object', 'properties': properties, 'required': list(required)}


STR, INT, BOOL, OBJ = {'type': 'string'}, {'type': 'integer'}, {'type': 'boolean'}, {'type': 'object'}
MAYBE_STR, MAYBE_INT = {'type': ['string', 'null']}, {'type': ['integer', 'null']}
STATUS = {'type': 'string', 'enum': ['held', 'in_transit', 'sale_pending', 'resold', 'removed'],
          'description': 'held 在库；in_transit 在途；sale_pending 售出中；resold 已卖出；removed 在回收站'}
COPY = out({'id': STR, 'revision': INT, 'status': STATUS,
            'location': {'type': ['string', 'null'], 'enum': ['domestic', 'overseas', None]},
            'catalogNumber': MAYBE_STR, 'barcode': MAYBE_STR, 'artist': STR, 'title': STR,
            'label': {'type': ['string', 'null'], 'description': '贴在包装上的运输批次编号，如 261209-07'}},
           ['id', 'revision', 'status', 'catalogNumber', 'barcode'])


def page(key, item, **extra):
    return out({key: {'type': 'array', 'items': item}, 'total': MAYBE_INT,
                'nextCursor': {'type': ['string', 'null'], 'description': '下一页的游标；null 表示没有了'}, **extra},
               [key, 'total', 'nextCursor'])


COPIES = page('copies', COPY)
PROFILE = out({'asOf': STR, 'weighting': OBJ, 'costModel': OBJ, 'turnover': OBJ, 'top': OBJ}, ['asOf'])
EVALUATION = out({'asOf': STR, 'results': {'type': 'array', 'items': out({'ref': STR, 'notes': {'type': 'array'}}, ['ref'])}},
                 ['results'])
ALBUMS = page('albums', out({'id': STR, 'artist': STR, 'title': STR, 'copies': INT,
                             'catalogNumbers': {'type': 'array', 'items': STR},
                             'barcodes': {'type': 'array', 'items': STR}}, ['id', 'artist', 'title', 'copies']),
              totalCopies=INT)
INVENTORY = page('copies', out({**COPY['properties'], 'hasSalesCopy': BOOL,
                                'medium': {'type': ['string', 'null'], 'enum': ['cd', 'vinyl', 'other', None]}}, COPY['required']),
                 unlistedCopies=INT, withPhotos=INT, unlistedWithPhotos=INT,
                 xianyuSync={'type':['object','null']})
ORDERS = out({'orders': {'type': 'array', 'items': out(
    {'orderId': MAYBE_STR, 'saleId': STR, 'paidDate': STR, 'items': {'type': 'array', 'items': STR},
     'buyerReceived': BOOL, 'settledDate': MAYBE_STR,
     'missing': {'type': 'array', 'items': {'type': 'string', 'enum': ['buyerReceived', 'settledDate']}}},
    ['saleId', 'paidDate', 'missing'])}, 'count': INT}, ['orders', 'count'])
PACKAGE = out({'id': STR, 'xianyuItemId': MAYBE_STR, 'revision': INT, 'photoRevision': INT, 'photoCount': INT, 'listed': BOOL,
               'facts': OBJ, 'salesCopy': out(dict(title=STR, body=STR, needsReview=BOOL)), 'download': {'type': ['object', 'null']}}, ['id', 'revision', 'photoRevision'])
SHIPPING = obj({'mode': {'type': 'string', 'enum': ['free', 'fixed', 'actual', 'pickup']}, 'amount': MONEY}, ['mode'])
LISTING_PLAN = out({'id': STR, 'title': STR, 'artist': STR, 'revision': INT, 'photoRevision': INT, 'photoCount': INT, 'description': MAYBE_STR,
                    'medium': MAYBE_STR, 'price': OBJ, 'shipping': OBJ, 'location': OBJ, 'ready': BOOL,
                    'missing': {'type': 'array', 'items': out({'code': STR, 'message': STR}, ['code', 'message'])},
                    'xianyuItemId': MAYBE_STR, 'sameAlbum': {'type': 'array', 'items': OBJ},
                    'download': {'type': ['object', 'null']}}, ['id', 'revision', 'photoRevision', 'ready', 'missing'])
ON_SALE = out({'complete': BOOL, 'seen': INT, 'verified': INT, **{k: {'type': 'array', 'items': OBJ} for k in
                ('priceChanges', 'unregistered', 'notSeen', 'needsReview')}}, ['complete', 'priceChanges', 'unregistered', 'needsReview'])
CORRECTED = out({'id': STR, 'revision': INT}, ['id', 'revision'])
RECEIPT = out({'id': STR, 'itemId': STR, 'revision': INT, 'url': STR, 'listed': BOOL, 'price': STR},
              ['id', 'itemId', 'revision', 'listed'])
LISTING_STATE = out({'id': STR, 'itemId': STR, 'status': {'type': 'string', 'enum': ['online', 'offline']},
                     'price': STR, 'revision': INT, 'listed': BOOL, 'url': STR},
                    ['id', 'itemId', 'status', 'revision', 'listed'])
ORDER = out({'saleId': STR, 'orderId': STR, 'status': STR}, ['saleId', 'orderId', 'status'])
