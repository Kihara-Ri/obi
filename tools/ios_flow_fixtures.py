"""通过固定样本、真实路由和 POST 幂等分发生成 iOS 流转契约。"""
import json
from email.message import Message
from uuid import UUID

from server import Services, idempotency, routes
from tools import seed_samples


class Response:
    def __init__(self, key=None, path=''):
        self.headers = Message()
        self.path = path
        if key:
            self.headers['Idempotency-Key'] = key

    def send(self, data, status=200, **options):
        self.status = status
        self.body = json.loads(data) if isinstance(data, bytes) else data
        self.options = options


def build_flow(data_dir):
    ids = seed_samples.seed(data_dir)
    store = seed_samples.open_store(data_dir)
    svc = Services(store=store, rates=store.rates)
    cases = []

    def post(name, path, body, status=200, *, previous=None):
        key = str(UUID(int=len(cases) + 1, version=4))
        # Swift Foundation 的紧凑 JSON 也会转义斜线，保留交给路由的确切字节。
        canonical = json.dumps(body, ensure_ascii=False, sort_keys=True, separators=(',', ':')).replace('/', r'\/')
        raw = canonical.encode()
        fn, access, needs_lock = routes.resolve_post(path)
        assert access is True
        h = Response(key)
        idempotency.dispatch(h, svc, path, raw, json.loads(raw), fn, needs_lock, session_json=True)
        assert h.status == status, (name, h.status, h.body)
        if status == 200:
            replay = Response(key)
            idempotency.dispatch(replay, svc, path, raw, json.loads(raw), fn, needs_lock, session_json=True)
            assert replay.status == status and replay.body == h.body
            assert replay.options['headers']['Idempotent-Replay'] == 'true'
        case = {'name': name, 'path': path, 'request': body, 'bodyUTF8': canonical,
                'status': h.status, 'result': h.body}
        if previous:
            case['previous'] = previous
        cases.append(case)
        return h.body

    def shipment(shipment_id):
        return next(s for s in store.backup()['shipments'] if s['id'] == shipment_id)

    def action(name, shipment_id, action, status=200, **extra):
        return post(name, '/api/shipment-action', {'id': shipment_id, 'action': action, **extra}, status)

    def edit(name, shipment_id, **changes):
        previous = shipment(shipment_id)
        metadata = {key: previous[key] for key in ('method', 'date', 'note')}
        return post(name, '/api/shipment-update', {'id': shipment_id, **metadata, **changes}, previous=previous)

    def bulk(name, action, *keys):
        return post(name, '/api/bulk', {'action': action, 'ids': [ids[key] for key in keys]})

    # 固定样本已有已签收包裹，其中一张售出中。
    initial = store.state()
    transit = next(s for s in initial['shipments'] if s['status'] == 'transit')
    arrived = next(s for s in initial['shipments'] if s['status'] == 'arrived')
    action('undo-arrive-blocked', arrived['id'], 'undo_arrive', 400)

    # 改日元发货日的网页正文没有金额字段，仍由服务器按新日期重算。
    edit('edit-date-jpy', transit['id'], date='2026-09-01')
    dated = shipment(transit['id'])
    assert dated['batch'] == transit['batch'] and dated['cost'] != transit['cost']

    main = post('create-jpy', '/api/shipments',
                {'ids': [ids['natsukusa'], ids['spiderland']], 'method': 'EMS', 'currency': 'JPY',
                 'date': '2026-09-26', 'cost': '1145', 'packing': '75', 'note': '示例运费/打包费'})['id']
    other = post('create-cny', '/api/shipments',
                 {'ids': [ids['dsotm-en']], 'method': '国际航空信函', 'currency': 'CNY',
                  'date': '2026-09-26', 'cost': '0', 'packing': '0', 'note': ''})['id']
    assert shipment(other)['batch'] == '260926B'

    post('join', '/api/shipment-update', {'id': main, 'add': [ids['synchronicity']]})
    edit('edit-metadata', main, method='国际小包 · 航空', note='示例改运输方式')
    edit('edit-add', main, add=[ids['lift-fists']])
    edit('edit-remove', main, remove=[ids['spiderland']])
    retained = shipment(main)
    assert (retained['cost'], retained['packing']) == ('53.82', '3.53')
    edit('edit-combined', main, cost='60.01', packing='5.01', currency='CNY',
         add=[ids['spiderland']], remove=[ids['lift-fists']])
    combined = shipment(main)
    assert combined['batch'] == retained['batch'] and combined['nextLabel'] == 6
    assert sum(int(item['fee'].replace('.', '')) for item in combined['items']) == 6001
    assert sum(int(item['packing'].replace('.', '')) for item in combined['items']) == 501

    action('arrive', main, 'arrive', date='2026-10-02')
    action('undo-arrive', main, 'undo_arrive')
    action('cancel', main, 'cancel')

    bulk('to-domestic', 'to_domestic', 'lift-fists')
    bulk('undo-to-domestic', 'undo_to_domestic', 'lift-fists')
    # 用固定样本中已签收的副本验证审计恢复批次、编号及上架标记。
    store.bulk({'ids': [ids['frengers']], 'action': 'list'})
    bulk('to-overseas-one', 'to_overseas', 'frengers')
    bulk('undo-to-overseas-one', 'undo_to_overseas', 'frengers')
    record = next(r for r in store.backup()['records'] if r['id'] == ids['frengers'])
    assert record['status'] == 'domestic' and record['listed']
    assert record['shipmentId'] == arrived['id'] and record['label'].startswith(arrived['batch'] + '-')
    bulk('to-overseas-many', 'to_overseas', 'meddle', 'wywh')
    bulk('undo-to-overseas-many', 'undo_to_overseas', 'meddle', 'wywh')
    # 同一副本再次移库后改了上架标记，撤销必须按审计版本拒绝。
    store.bulk({'ids': [ids['wywh']], 'action': 'to_overseas'})
    store.bulk({'ids': [ids['wywh']], 'action': 'list'})
    post('undo-to-overseas-stale', '/api/bulk',
         {'action': 'undo_to_overseas', 'ids': [ids['wywh']]}, 400)
    bulk('delete-one', 'delete', 'natsukusa')
    bulk('delete-many', 'delete', 'spiderland', 'meddle')
    bulk('restore', 'restore', 'life-continues')

    rate = Response(path='/api/rate?date=2026-09-26')
    routes.api_rate(rate, svc)
    assert rate.status == 200 and rate.body['rate'] == '4.70'
    return {'cases': cases, 'rate': rate.body, 'ids': ids,
            'initial': {key: initial[key] for key in ('records', 'sales', 'shipments', 'settings', 'modules')}}
