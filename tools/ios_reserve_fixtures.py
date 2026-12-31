"""生成客户委托、交付、买入草稿的生产路由样例。"""
from unittest.mock import patch
import json
from uuid import UUID

from server import Services, idempotency, routes
from tools import seed_samples
from tools.ios_fixture_support import FIXED_TIME, GENERATOR, Response


def build_reserve(data_dir):
    """以固定样本副本走真实委托、交付和草稿写入路由。"""
    from server.purchasing import purchase_drafts

    ids = seed_samples.seed(data_dir)
    store = seed_samples.open_store(data_dir)
    services = Services(store=store)
    steps = []

    def settings():
        raw = store.state()['settings']
        return {key: raw[key] for key in ('reservations-v1', 'purchase-drafts-v1') if key in raw}

    def post(name, path, body, *, status=200):
        handler, access, lock = routes.resolve_post(path)
        assert access is True
        request = json.dumps(body, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode()
        response = Response(str(UUID(int=len(steps) + 500, version=4)), path)
        before = settings()
        idempotency.dispatch(response, services, path, request, json.loads(request), handler, lock, session_json=True)
        assert response.status == status, (name, response.status, response.body)
        steps.append({'name': name, 'path': path, 'request': request.decode(), 'body': response.body,
                      'before': before, 'after': settings(), 'status': response.status})
        return response.body

    def act(name, action, *, status=200, revision=None, **fields):
        if revision is None:
            revision = settings().get('reservations-v1', {}).get('revision', 0)
        return post(name, '/api/reservations', {'action': action, 'expectedRevision': revision, **fields}, status=status)

    def item(title, artist='King Crimson', requirement='', note='', deposit=''):
        return {'title': title, 'artist': artist, 'requirement': requirement, 'note': note, 'deposit': deposit}

    created = act('new_order', 'new_order', customer={'name': '样本客户'},
                  order={'due': '2026-12-18', 'note': '样本委托', 'deposit': '10'},
                  items=[item('Red', deposit='20'), item('Discipline')])
    person, = created['people']
    order, = person['orders']
    pid, oid = person['id'], order['id']
    red, extra = [entry['id'] for entry in order['items']]
    act('save_person', 'save_person', person={'id': pid, 'name': '样本客户 A', 'note': '样本备注'})
    act('save_order', 'save_order', personId=pid, order={'id': oid, 'due': '2026-12-19', 'note': '',
                                                       'deposit': '10.00', 'deposits': {red: '21.50', extra: ''}})
    act('save_item', 'save_item', personId=pid, orderId=oid,
        item={'id': extra, **item('Discipline', requirement='初回限定'), 'price': '', 'postage': '', 'packing': ''})
    act('found_without_copy', 'found', personId=pid, itemId=red, recordId=None)
    act('unlink_without_copy', 'unlink', personId=pid, itemId=red)
    act('found', 'found', personId=pid, itemId=red, recordId=ids['red'])
    act('unlink', 'unlink', personId=pid, itemId=red)
    act('stale', 'found', personId=pid, itemId=red, recordId=ids['red'], revision=0, status=409)
    act('refound', 'found', personId=pid, itemId=red, recordId=ids['red'])
    act('delete_item', 'delete_item', personId=pid, itemId=extra)
    result = act('add_items', 'add_items', personId='me', orderId='me',
                 items=[{key: value for key, value in item('The Dark Side of the Moon', 'Pink Floyd').items() if key != 'deposit'}])
    wanted, = result['mine']
    post('deliver', '/api/sales', {'ids': [ids['red']], 'prices': {ids['red']: '135'}, 'date': '2026-12-04',
                                   'fees': '0', 'postage': '0', 'packing': '0', 'channel': '私人',
                                   'address': '样本客户 A', 'orderId': '', 'note': '', 'currency': 'CNY',
                                   'reservation': pid})
    act('delete_locked_order', 'delete_order', personId=pid, orderId=oid, status=400)
    act('delete_locked_person', 'delete_person', personId=pid, status=400)
    spare = act('new_for_existing', 'new_order', customer={'id': pid},
                order={'due': '', 'note': '', 'deposit': ''}, items=[item('Islands')])
    act('delete_order', 'delete_order', personId=pid, orderId=spare['people'][0]['orders'][-1]['id'])
    other = act('new_other', 'new_order', customer={'name': '样本客户 B'},
                order={'due': '', 'note': '', 'deposit': ''}, items=[item('Larks’ Tongues in Aspic')])
    act('delete_person', 'delete_person', personId=other['people'][-1]['id'])

    with (patch.object(purchase_drafts, 'uuid4', side_effect=[UUID(int=800), UUID(int=801)]),
          patch.object(purchase_drafts, 'now', return_value=FIXED_TIME.replace(tzinfo=None).isoformat())):
        drafts = purchase_drafts.add(store, [
            {'title': 'Red', 'artist': 'King Crimson', 'price': '1800'},
            {'title': 'The Dark Side of the Moon', 'artist': 'Pink Floyd', 'price': '125', 'currency': 'CNY', 'wantedItemId': wanted['id']},
        ], via='MCP · 样本')['drafts']
    post('discard_draft', '/api/purchase-drafts/discard', {'id': drafts[0]['id']})
    new_record = dict(dict(seed_samples.RECORDS)['dsotm-jp'])
    new_record.update(obi='带侧标', releaseInfo={'format': 'CD', 'pendingRelease': '1', 'countryOverride': 'JP'})
    new_record.update(price='125', date='2026-12-04', location='样本购买渠道', currency='CNY',
                      purchaseDraft=drafts[1]['id'])
    saved = post('take_draft', '/api/records', new_record)
    assert settings()['reservations-v1']['mine'][0]['recordId'] == saved['ids'][0]
    post('take_draft_twice', '/api/records', new_record, status=409)
    return {'cases': steps, 'generator': GENERATOR}
