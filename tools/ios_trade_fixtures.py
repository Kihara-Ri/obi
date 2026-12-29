"""从样本账本实际执行交易 Web 路由，保存请求字节、结果和派生状态。"""
import json

from domain import ValidationError
from server import Services
from server.routes import GET, POST
from tools import seed_samples


class Reply:
    """接收生产路由的回复。生成样例无需监听端口或安装第三方依赖。"""

    def __init__(self, path):
        self.path = path
        self.headers = {}
        self.result = None

    def send(self, body, status=200, **_):
        self.result = {'status': status, 'body': json.loads(body) if isinstance(body, bytes) else body}


def sale_body(prices, date, **fields):
    # SaleForm.tsx 的初值展开，不使用服务端兼容的 gross 总价。选「已发货」时把售出日记为发货日。
    if not fields.get('awaitingShip') and not fields.get('shipWith'):
        fields = {'awaitingShip': False, 'shippedDate': date, **fields}
    return {'prices': prices, 'ids': list(prices), 'date': date, 'fees': '0', 'postage': '0', 'packing': '0',
            'channel': '闲鱼', 'address': '', 'orderId': '', 'note': '', 'currency': 'CNY', **fields}


def build_trades(data_dir):
    ids = seed_samples.seed(data_dir)
    store = seed_samples.open_store(data_dir)
    service = Services(store=store, rates=store.rates)
    steps = []

    def read(path, url=None):
        reply = Reply(url or path)
        GET[path](reply, service)
        return reply.result['body']

    def state():
        return read('/api/state')

    def find(sale_id):
        return next(sale for sale in state()['sales'] if sale['id'] == sale_id)

    def snapshot():
        result = state()
        # 销售/副本保留完整服务端行。运输表本波只需要关联副本已经下发的编号。
        return {key: result[key] for key in ('sales', 'records', 'modules')}

    def post(name, path, body, *, sale_id=None, source='app', status=200):
        reply = Reply(path)
        before = find(sale_id) if sale_id else None
        # 网页字段值独立于 Swift 实现。先编成紧凑有序字节，再解码后送入实际路由。
        encoded = json.dumps(body, ensure_ascii=False, sort_keys=True, separators=(',', ':'))
        try:
            POST[path][0](reply, service, json.loads(encoded))
        except ValidationError as error:
            reply.send({'error': str(error)}, 400)
        result = reply.result
        if result['status'] != status:
            raise AssertionError((name, result))
        sale_id = sale_id or result['body'].get('id') or result['body'].get('saleId')
        after = find(sale_id) if sale_id else None
        copy_ids = {i['recordId'] for i in after['items']} if after else set()
        steps.append({'name': name, 'source': source, 'path': path, 'request': encoded, 'result': result,
                      'before': before, 'after': after, 'copyStatuses': {
                          row['id']: row['status'] for row in state()['records'] if row['id'] in copy_ids}})
        return sale_id

    def sell(name, prices, date, source='app', **fields):
        return post(name, '/api/sales', sale_body({ids[key]: value for key, value in prices.items()}, date, **fields),
                    source=source)

    def action(name, sale, verb, source='app', **fields):
        return post(name, '/api/sale-action', {'id': sale, 'action': verb, **fields}, sale_id=sale, source=source)

    single = sell('single', {'court-jp': '150.50'}, '2026-12-01', address='示例买家收件地',
                  orderId='DEMO-SINGLE', note='示例：买家确认后到账', fees='5.01', postage='9.51', packing='1')
    action('receive', single, 'receive', date='2026-12-03')
    post('completed-fees', '/api/sale-update', {'id': single, 'fees': '5.51', 'postage': '9.51', 'packing': '1.10'},
         sale_id=single)

    bundle = sell('bundle', {'meddle': '1001', 'minecraft': '2002', 'dsotm-jp': '0'}, '2026-12-04',
                  channel='メルカリ', currency='JPY', fees='108', postage='2249', packing='127')
    post('bundle-prices', '/api/sale-update', {
        'id': bundle, 'fees': '109', 'postage': '2249', 'packing': '129',
        'prices': {ids['meddle']: '1100', ids['minecraft']: '2050', ids['dsotm-jp']: '100'},
    }, sale_id=bundle)

    cancelled = sell('private-single', {'spiderland': '60'}, '2026-12-04', channel='私人', address='示例买家')
    action('cancel', cancelled, 'cancel', date='2026-12-05')
    refunded = sell('refund-sale', {'natsukusa': '120'}, '2026-12-02', fees='6.60', postage='7.70', packing='0.50')
    action('refund-unshipped', refunded, 'refund', refund='120.00', date='2026-12-05', unshipped=True, returned=False)
    action('undo-unshipped', refunded, 'undo_refund', date='2026-12-05')
    action('refund-again', refunded, 'refund', refund='120.00', date='2026-12-05', unshipped=True, returned=False)

    returned = sell('return-sale', {'synchronicity': '130'}, '2026-12-02', fees='3.05', postage='6.50', packing='0.20')
    action('returned-blank-postage', returned, 'refund', refund='130.00', date='2026-12-05',
           unshipped=False, returned=True, returnPostage='')
    action('return-postage', returned, 'return_postage', returnPostage='8.90')
    action('undo-returned', returned, 'undo_refund', date='2026-12-06')
    action('returned-with-postage', returned, 'refund', refund='125.50', date='2026-12-06',
           unshipped=False, returned=True, returnPostage='4.12')
    action('clear-return-postage', returned, 'return_postage', returnPostage='')
    action('correct-return-postage', returned, 'return_postage', returnPostage='4.12')

    # 用固定样本副本验证同一 SaleForm 的预定交付分支及已收定金。
    store.change_reservations({'action': 'new_order', 'expectedRevision': 0, 'customer': {'name': '示例委托人'},
                               'order': {}, 'items': [{'title': 'Red', 'deposit': '20.00'}]})
    doc = state()['settings']['reservations-v1']
    person = doc['people'][0]
    store.change_reservations({'action': 'found', 'expectedRevision': doc['revision'], 'personId': person['id'],
                               'itemId': person['orders'][0]['items'][0]['id'], 'recordId': ids['red']})
    sell('private-delivery', {'red': '135.00'}, '2026-12-04', channel='私人',
         address=person['name'], reservation=person['id'])

    # 旧客户端仅退款仍能读取，现行表单没有这一写入口。
    legacy_sale = sell('legacy-refund-sale', {'shall-we': '100'}, '2026-11-13')
    post('legacy-refund', '/api/sale-action', {'id': legacy_sale, 'action': 'refund', 'refund': '20',
                                            'date': '2026-11-15'}, sale_id=legacy_sale, source='legacy')

    # 通过已付款及两次结算回执路径，观察未齐、齐全与到账排序。
    store.bulk({'ids': [ids['wywh']], 'action': 'list',
                'listing': {'channel': '闲鱼', 'url': 'https://www.goofish.com/item?id=98765432'}})
    order = 'DEMO-X03'
    agent_sale = post('agent-paid', '/api/trading/agent/orders',
                      {'orderId': order, 'itemId': '98765432', 'date': '2026-12-10',
                       'gross': '180.00', 'fees': '12.00'}, source='agent')
    paid = snapshot()
    post('agent-fees', '/api/sale-update', {'id': agent_sale, 'fees': '10.00', 'postage': '6.00', 'packing': '0'},
         sale_id=agent_sale)
    post('agent-price-rejected', '/api/sale-update', {'id': agent_sale, 'prices': {ids['wywh']: '181'}},
         sale_id=agent_sale, source='probe', status=400)
    post('agent-settled-date', '/api/trading/agent/settlements',
         {'orderId': order, 'settledDate': '2026-12-11'}, sale_id=agent_sale, source='agent')
    partial = snapshot()
    post('agent-buyer-received', '/api/trading/agent/settlements',
         {'orderId': order, 'buyerReceived': True}, sale_id=agent_sale, source='agent')

    # 定金与发货放在既有快照之后，不改动它们的笔数和排序。
    final = snapshot()
    doc = state()['settings']['reservations-v1']
    store.change_reservations({'action': 'new_order', 'expectedRevision': doc['revision'], 'customer': {'id': person['id']},
                               'order': {}, 'items': [{'title': 'Frengers', 'deposit': ''}]})
    doc = state()['settings']['reservations-v1']
    item = doc['people'][0]['orders'][-1]['items'][0]['id']
    store.change_reservations({'action': 'found', 'expectedRevision': doc['revision'], 'personId': person['id'],
                               'itemId': item, 'recordId': ids['frengers']})
    held = sell('deposit-sale', {'whats-going-on': '150'}, '2026-12-12', source='progress',
                awaitingShip=True, deposit='40', due='2027-02-10')
    mate = sell('plain-sale', {'slowriot': '58'}, '2026-12-05', source='progress')
    action('terms', mate, 'terms', source='progress', awaitingShip=True, due='', balancePaid='', deposit='',
           buyer=person['id'])
    waiting = snapshot()
    action('pay-balance', held, 'pay_balance', source='progress', date='2027-02-10')
    post('ship', '/api/sale-action', {'ids': [held], 'action': 'ship', 'date': '2027-02-11', 'postage': '8'},
         sale_id=held, source='progress')
    sell('merged-delivery', {'frengers': '100'}, '2026-12-14', source='progress', postage='20', channel='私人',
         address=person['name'], reservation=person['id'], shipWith=[mate])
    shipped = snapshot()

    # 收货之后才退（D-078）：只退款、买家留着，撤销后再退货。
    action('late-kept', single, 'refund', date='2026-12-20', refund='20.00', unshipped=False, returned=False)
    action('undo-late-kept', single, 'undo_refund', date='2026-12-20')
    action('late-returned', single, 'refund', date='2026-12-21', refund='150.50', unshipped=False, returned=True, returnPostage='8.00')

    return {'cases': steps, 'keys': ids, 'snapshots': {'paid': paid, 'partial': partial, 'final': final,
                                                         'waiting': waiting, 'shipped': shipped, 'late': snapshot()},
            'quote': read('/api/rate', '/api/rate?date=2026-12-04')}
