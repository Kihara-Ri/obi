"""用真实路由跑一组操作，记录回执与账本状态，供 iPhone 本机账本逐步对照（D-074）。"""
import base64
import json
import os
import time
from contextlib import contextmanager
from datetime import date
from pathlib import Path
from unittest.mock import patch
from uuid import UUID

from rates import RateService
from server import Services, idempotency, routes
from storage import Store
from tools.ios_fixture_support import FIXED_TIME, GENERATOR, Response

START = int(FIXED_TIME.timestamp())
TODAY = FIXED_TIME.date().isoformat()
RATES = {'2026-09-01': '4.8200', '2026-09-04': '4.8313', '2026-09-25': '4.9100', '2026-10-01': '4.7777',
         '2026-11-20': '4.8050', '2026-12-10': '4.8877'}
PIXEL = base64.b64encode(b'\xff\xd8\xff\xe0obi-local-fixture').decode()
JP = {'country': 'JP', 'format': 'CD', 'manualRelease': '1', 'packaging': 'Jewel Case'}
CN = {'country': 'CN', 'format': 'Vinyl', 'pendingRelease': '1', 'catalogNumber': 'EX-001'}


class FixedDate(date):
    @classmethod
    def today(cls): return cls.fromisoformat(TODAY)


@contextmanager
def utc():
    """回执时间按本地时区落库，固定为 UTC 才能在任何机器上生成同样的字节。"""
    before = os.environ.get('TZ')
    os.environ['TZ'] = 'UTC'
    time.tzset()
    try:
        yield
    finally:
        if before is None: os.environ.pop('TZ')
        else: os.environ['TZ'] = before
        time.tzset()


class Script:
    def __init__(self, folder):
        rates = RateService(None, fetch=lambda start, end: {d: v for d, v in RATES.items() if start <= d <= end},
                            today=lambda: TODAY, now=lambda: START)
        self.store = Store(Path(folder) / 'albums.sqlite3', rates)
        self.services = Services(store=self.store)
        self.steps = []

    def run(self, path, body, *, expect=200):
        number = len(self.steps) + 1
        key, at = str(UUID(int=number, version=4)), START + number * 60
        raw = json.dumps(body, ensure_ascii=False).encode()
        response = Response(key, path)
        response.headers['Operation-Time'] = str(at)
        handler, _, lock = routes.resolve_post(path)
        try:
            idempotency.dispatch(response, self.services, path, raw, json.loads(raw), handler, lock, session_json=True)
            status, reply = response.status, response.body
        except Exception as error:
            status, reply = routes_error(error)
        assert status == expect, (path, body, status, reply)
        state = json.loads(json.dumps(self.store.state()))
        state['audit'] = state['audit'][-3:]
        self.steps.append({'key': key, 'at': at, 'path': path, 'body': raw.decode(), 'status': status, 'reply': reply,
                           'state': state, 'favorites': self.store.album_favorites()['favorites']})
        return reply

    def record(self, ident):
        return next(r for r in self.store.state()['records'] if r['id'] == ident)

    def reserve(self, action, *, expect=200, **fields):
        doc = self.store.state()['settings'].get('reservations-v1') or {'revision': 0}
        return self.run('/api/reservations', {'action': action, 'expectedRevision': doc['revision'], **fields}, expect=expect)


def routes_error(error):
    from domain import ConflictError, ValidationError
    if not isinstance(error, ValidationError): raise error
    return (409 if isinstance(error, ConflictError) else 400), {'error': str(error)}


def album(title, artist, info=JP, **fields):
    return {'title': title, 'artist': artist, 'version': 'Jewel Case', 'obi': '带侧标', 'releaseInfo': info, 'price': '1800',
            'currency': 'JPY', 'date': '2026-09-05', 'location': '示例唱片店', 'photos': [], **fields}


def compact(steps):
    """只写与上一步不同的部分，免得每步重复整份账本。没变的行只留编号，由 ObiLocalTests 的 expanded 还原。"""
    before = {}
    for step in steps:
        now, step['state'] = step['state'], {}
        assert before.keys() <= now.keys()
        for table, value in now.items():
            if table in before and before[table] == value: continue
            if table in ('records', 'sales', 'shipments', 'audit'):
                known = {row['id']: row for row in before.get(table, [])}
                value = [row['id'] if known.get(row['id']) == row else row for row in value]
            step['state'][table] = value
        before = now
    return steps


def build_local(folder):
    with utc(), patch('financial_rates.date', FixedDate):
        script = Script(folder)
        ids = inventory(script)
        shipping(script, ids)
        selling(script, ids)
        reserving(script, ids)
        return {'generator': GENERATOR, 'today': TODAY, 'rates': RATES, 'steps': compact(script.steps)}


def inventory(s):
    s.run('/api/modules', {'enabled': {'acquisition': True, 'trading': True, 'circulation': True, 'showcase': True},
                           'startPage': 'gallery'})
    photo = 'data:image/jpeg;base64,' + PIXEL
    batch = s.run('/api/records', {'batchFees': '100', 'allocation': 'price', 'items': [
        album('示例甲', 'Artist B', cover=photo, photos=[photo, photo], packaging={'structure': 'jewel', 'photos': {'front': 1}}),
        album('示例乙', 'artist a', price='2500', buyPostage='300', coupon='100.5'),
        album('示例丙', 'Artist C', price='333.33', date='2026-09-26', actual='17.2')]})['ids']
    one = s.run('/api/records', album('示例丁', 'Artist B', CN, currency='CNY', price='88', obi='', version='对开封套',
                                      vinyl={'size': '12', 'speed': '33', 'color': ' 透明红 ', 'mediaGrade': 'NM'}))['ids'][0]
    late = s.run('/api/records', album('示例甲', 'Artist B', date='2026-12-11', price='999', status='domestic'))['ids'][0]
    old = s.run('/api/records', album('［示例甲］', 'ARTIST B', date='2026-07-01'))['ids'][0]
    ids = [*batch, one, late, old]
    s.run('/api/records', album('', 'Artist B'), expect=400)
    s.run('/api/records', album('缺项', 'Artist B', {}, version='', obi=''), expect=400)
    s.run('/api/records', album('条码错', 'Artist B', {**JP, 'barcode': '4900000000001'}), expect=400)
    s.run('/api/records', {**album('优惠过大', 'X'), 'coupon': '9999'}, expect=400)
    s.run('/api/records', {'id': ids[0], 'revision': 1, 'price': '2000', 'fees': '40', 'date': '2026-09-30'})
    s.run('/api/records', {'id': ids[0], 'revision': 1, 'price': '1'}, expect=400)
    s.run('/api/records/metadata', {'id': ids[0], 'revision': 2, 'noteAlbum': '同专辑笔记', 'photos': [1],
                                    'releaseInfo': {**JP, 'countryOverride': 'US', 'label': ' 示例厂牌 '}, 'obi': ''})
    s.run('/api/records/metadata', {'id': ids[3], 'revision': 1, 'title': '示例丁 改', 'packaging': {'panels': 9}}, expect=400)
    s.run('/api/records/correction', {'id': ids[3], 'revision': 1, 'title': '示例丁 更正', 'catalogNumber': 'EX-002'})
    s.run('/api/records/correction', {'id': ids[3], 'revision': 1, 'title': 'x'}, expect=409)
    s.run('/api/album-favorites', {'recordId': ids[0], 'liked': True})
    s.run('/api/album-favorites', {'recordId': ids[1], 'liked': True})
    s.run('/api/album-favorites', {'recordId': ids[1], 'liked': False})
    group = s.run('/api/showcase/groups', {'action': 'create', 'expectedRevision': 0, 'name': '示例组', 'recordIds': ids[:2]})['groups'][0]
    s.run('/api/showcase/groups', {'action': 'update', 'expectedRevision': 1, 'id': group['id'], 'name': '改名', 'recordIds': [ids[1]]})
    s.run('/api/showcase/groups', {'action': 'delete', 'expectedRevision': 1, 'id': group['id']}, expect=409)
    s.run('/api/bulk', {'action': 'delete', 'ids': [ids[5]]})
    s.run('/api/bulk', {'action': 'restore', 'ids': [ids[5]]})
    s.run('/api/bulk', {'action': 'to_domestic', 'ids': [ids[5]]})
    s.run('/api/bulk', {'action': 'undo_to_domestic', 'ids': [ids[5]]})
    s.run('/api/bulk', {'action': 'undo_to_domestic', 'ids': [ids[5]]}, expect=400)
    return ids


def shipping(s, ids):
    first = s.run('/api/shipments', {'ids': ids[:3], 'method': 'EMS', 'cost': '1000', 'packing': '200', 'currency': 'JPY',
                                     'date': '2026-10-01', 'note': '示例'})['id']
    s.run('/api/shipment-update', {'id': first, 'duty': '35.55', 'dutyCurrency': 'CNY'})
    s.run('/api/shipment-update', {'id': first, 'remove': [ids[1]], 'add': [ids[5]]})
    s.run('/api/shipment-update', {'id': first, 'date': '2026-11-22', 'method': '海运'})
    s.run('/api/shipment-update', {'id': first, 'remove': [ids[0], ids[2], ids[5]]}, expect=400)
    s.run('/api/shipment-action', {'id': first, 'action': 'arrive', 'date': '2026-12-01'})
    s.run('/api/shipment-action', {'id': first, 'action': 'undo_arrive'})
    s.run('/api/shipment-action', {'id': first, 'action': 'arrive', 'date': '2026-12-02'})
    s.run('/api/bulk', {'action': 'to_overseas', 'ids': [ids[5]]})
    s.run('/api/bulk', {'action': 'undo_to_overseas', 'ids': [ids[5]]})
    future = s.run('/api/shipments', {'ids': [ids[1]], 'method': '空运', 'cost': '500', 'currency': 'JPY', 'date': '2026-12-20'})['id']
    s.run('/api/shipment-action', {'id': future, 'action': 'cancel'})
    s.run('/api/shipments', {'ids': [ids[0]], 'method': 'EMS', 'cost': '1', 'date': '2026-10-01'}, expect=400)


def selling(s, ids):
    listing = {'mode': 'list', 'entries': [{'id': ids[0], 'revision': s.record(ids[0])['revision'], 'channel': '闲鱼',
                                            'url': 'https://www.goofish.com/item?id=123'}]}
    s.run('/api/listing/details', listing)
    s.run('/api/listing/details', listing, expect=409)
    s.run('/api/bulk', {'action': 'list', 'ids': [ids[3]], 'listing': {'channel': '朋友', 'url': ''}})
    s.run('/api/bulk', {'action': 'list', 'ids': [ids[3]], 'listing': {'url': 'ftp://x'}}, expect=400)
    sale = s.run('/api/sales', {'ids': [ids[0], ids[2]], 'prices': {ids[0]: '199', ids[2]: '50.01'}, 'fees': '1.49',
                                'postage': '12', 'packing': '0.05', 'date': '2026-12-03', 'address': ' 示例地址 '})['id']
    s.run('/api/sale-update', {'id': sale, 'postage': '13', 'prices': {ids[0]: '198', ids[2]: '50.01'}})
    s.run('/api/sale-action', {'id': sale, 'action': 'refund', 'refund': '20', 'date': '2026-12-04', 'returned': True,
                               'returnPostage': '9.99'})
    s.run('/api/sale-action', {'id': sale, 'action': 'return_postage', 'returnPostage': '8'})
    s.run('/api/sale-action', {'id': sale, 'action': 'undo_refund'})
    s.run('/api/sale-action', {'id': sale, 'action': 'refund', 'refund': '248.01', 'date': '2026-12-04', 'unshipped': True})
    s.run('/api/sale-action', {'id': sale, 'action': 'undo_refund'})
    s.run('/api/sale-action', {'id': sale, 'action': 'receive', 'date': '2026-12-05'})
    s.run('/api/sale-action', {'id': sale, 'action': 'cancel'}, expect=400)
    late_refund(s, sale)
    yen = s.run('/api/sales', {'ids': [ids[4]], 'gross': '3000', 'fees': '100', 'currency': 'JPY', 'date': '2026-11-21'})['id']
    s.run('/api/sale-update', {'id': yen, 'fees': '150'})
    s.run('/api/sale-action', {'id': yen, 'action': 'cancel'})
    s.run('/api/sales', {'ids': [ids[0]], 'gross': '1', 'date': '2026-12-06'}, expect=400)


def late_refund(s, sale):
    """收货之后才退款、退货（D-078）。"""
    def refund(expect=200, **fields): return s.run('/api/sale-action', {'id': sale, 'action': 'refund', 'refund': '20', **fields}, expect=expect)
    def undo(): return s.run('/api/sale-action', {'id': sale, 'action': 'undo_refund'})
    refund(400, date='2026-12-04', returned=True)
    refund(400, date='2026-12-07', unshipped=True)
    refund(date='2026-12-07')
    undo()
    refund(date='2026-12-08', returned=True, returnPostage='7')
    undo()


def reserving(s, ids):
    wish = {'title': '示例乙', 'artist': 'artist a', 'requirement': '初版', 'deposit': '12.345'}
    doc = s.reserve('new_order', customer={'name': '示例客户'}, order={'due': '2026-12-30', 'deposit': '30', 'note': ''},
                    items=[wish, {'title': '另一张', 'artist': '', 'albumId': 'discogs-m123', 'source': 'discogs', 'year': '1999'}])
    person = doc['people'][0]
    order = person['orders'][0]
    first, second = order['items']
    same = s.reserve('new_order', customer={'name': '示例客户'}, order={}, items=[{'title': '同名客户再来一单', 'artist': ''}])
    s.reserve('save_person', person={'id': person['id'], 'name': '示例客户 改', 'note': '备注'})
    s.reserve('save_person', person={'name': '第二位', 'note': ''})
    s.reserve('save_order', personId=person['id'], order={'id': order['id'], 'due': '', 'deposit': '40', 'note': 'n',
                                                          'deposits': {second['id']: '5'}})
    s.reserve('save_item', personId=person['id'], orderId=order['id'], item={**wish, 'id': first['id'], 'note': '改'})
    s.reserve('found', personId=person['id'], itemId=first['id'], recordId=ids[4])
    s.run('/api/bulk', {'action': 'list', 'ids': [ids[4]]}, expect=400)
    s.reserve('unlink', personId=person['id'], itemId=first['id'])
    s.reserve('found', personId=person['id'], itemId=first['id'], recordId=ids[4])
    s.reserve('delete_item', personId=person['id'], itemId=second['id'])
    s.reserve('add_items', personId='me', orderId='me', items=[{'title': '自己想要', 'artist': '某人', 'deposit': '1'}])
    mine = s.store.state()['settings']['reservations-v1']['mine'][0]
    s.reserve('found', personId='me', itemId=mine['id'], recordId='')
    s.reserve('delete_order', personId=person['id'], orderId=same['people'][0]['orders'][1]['id'])
    sale = s.run('/api/sales', {'ids': [ids[4]], 'gross': '120', 'date': '2026-12-08', 'reservation': person['id']})['id']
    s.reserve('delete_person', personId=person['id'], expect=400)
    s.run('/api/sale-action', {'id': sale, 'action': 'cancel'})
    s.run('/api/reservations', {'action': 'delete_person', 'expectedRevision': 1, 'personId': person['id']}, expect=409)
    progressing(s, ids, person['id'])
    s.run('/api/modules', {'enabled': {'acquisition': False, 'trading': False, 'circulation': False, 'showcase': False}})
    s.run('/api/records', {'title': '只收藏', 'artist': 'Artist D', 'version': 'Jewel Case', 'obi': '无侧标', 'releaseInfo': JP})
    s.run('/api/sales', {'ids': [ids[4]], 'gross': '1', 'date': '2026-12-08'}, expect=400)


def progressing(s, ids, person):
    """定金、尾款、发货与合并发货（D-075）。"""
    def act(verb, sale, expect=200, **fields): return s.run('/api/sale-action', {'id': sale, 'action': verb, **fields}, expect=expect)
    def ship(sales, expect=200, **fields): return s.run('/api/sale-action', {'action': 'ship', 'ids': sales, **fields}, expect=expect)
    base = {'ids': [ids[1]], 'gross': '150', 'postage': '6', 'date': '2026-12-06'}
    s.run('/api/sales', {**base, 'deposit': '150.01'}, expect=400)
    s.run('/api/sales', {**base, 'awaitingShip': 'yes'}, expect=400)
    s.run('/api/sales', {**base, 'buyer': 'nobody'}, expect=400)
    held = s.run('/api/sales', {**base, 'deposit': '40.005', 'due': '2026-12-20', 'awaitingShip': True, 'buyer': person})['id']
    act('receive', held, 400, date='2026-12-08')
    act('pay_balance', held, 400, date='2026-12-05')
    act('pay_balance', held, 400, date='')
    act('pay_balance', held, date='2026-12-07')
    act('pay_balance', held, 400, date='2026-12-08')
    act('terms', held, 400, due='12-20')
    act('terms', held, 400, awaitingShip=False, shippedDate='')
    act('terms', held, 400, awaitingShip=False, shippedDate='2026-12-01')
    act('terms', held, deposit='', awaitingShip=True)
    act('terms', held, deposit='40', due='2026-12-20', balancePaid='', buyer='')
    s.run('/api/sale-update', {'id': held, 'prices': {ids[1]: '39.99'}}, expect=400)
    s.run('/api/sale-update', {'id': held, 'prices': {ids[1]: '40'}})
    s.run('/api/sale-update', {'id': held, 'prices': {ids[1]: '120'}})

    pair = s.run('/api/sales', {'ids': [ids[3], ids[5]], 'gross': '90', 'postage': '5', 'date': '2026-12-07'})['id']
    ship([held, pair], 400, date='2026-12-08')
    act('terms', pair, awaitingShip=True, shippedDate=None, buyer=person)
    ship([held, pair], 400, date='2026-12-08')
    act('terms', held, buyer=person)
    ship([], 400, date='2026-12-08')
    ship([held, 'missing'], 400, date='2026-12-08')
    ship([held, pair], 400, date='2026-12-06')
    ship([held, pair, held], date='2026-12-08', postage='10.01')
    ship([held], 400, date='2026-12-08')
    act('terms', pair, awaitingShip=False, shippedDate='2026-12-08')
    act('terms', pair, awaitingShip=False, shippedDate='2026-12-09')
    act('terms', pair, awaitingShip=True)

    delivery = {'ids': [ids[4]], 'gross': '120', 'postage': '20', 'date': '2026-12-08', 'reservation': person}
    s.run('/api/sales', {**delivery, 'deposit': '1'}, expect=400)
    s.run('/api/sales', {**delivery, 'shipWith': [held]}, expect=400)
    given = s.run('/api/sales', {**delivery, 'shipWith': [pair], 'shippedDate': '2026-12-10'})['id']
    act('terms', given, 400, buyer=person)
    act('terms', given, deposit='', buyer='', due='2026-12-30')
    act('receive', held, date='2026-12-11')
    act('terms', held, 400, due='')
    act('cancel', pair)
    act('cancel', given)

    alone = s.run('/api/sales', {'ids': [ids[3]], 'gross': '30', 'postage': '4', 'date': '2026-12-09', 'awaitingShip': True})['id']
    ship([alone], date='2026-12-10')
    act('terms', alone, awaitingShip=True)
    act('refund', alone, refund='30', date='2026-12-11', unshipped=True)
    act('undo_refund', alone)
    ship([alone], date='2026-12-11', postage='')
    act('cancel', alone)
    yen = s.run('/api/sales', {'ids': [ids[3]], 'gross': '3000', 'currency': 'JPY', 'date': '2026-11-21', 'awaitingShip': True})['id']
    act('terms', yen, 400, deposit='5')
    act('terms', yen, deposit='0', buyer=None)
    ship([yen], 400, date='2026-12-10', postage='1')
    ship([yen], date='2026-12-10')
    act('cancel', yen)
