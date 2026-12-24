"""固定样本经正式 HTTP 入口选专辑、入库、绑定、交付、到账，重试每一步。"""
import json
from unittest.mock import patch

from server import Services, make_handler
from server.catalog.release_catalog import ReleaseCatalog
from tests.idempotency_fixture import IdempotencyFixture, SAMPLE
from tools import seed_samples


class ReservationDeliveryFlowTests(IdempotencyFixture):
    def test_selected_album_new_copy_delivered_and_received_once(self):
        directory = self.root / 'sample'
        seed_samples.seed(directory)
        store = seed_samples.open_store(directory)
        catalog = ReleaseCatalog()
        self.handler = make_handler(Services(store=store, auth=self.auth, releases=catalog, rates=store.rates))
        baseline = store.state()
        sample = SAMPLE['dsotm-jp']

        # 只替换外部目录响应，检索结果和委托字段都走应用的正式接口。
        group = {'id': 'e6b8e6e9-74f2-325d-b4f0-807354f2be6b', 'title': sample['title'],
                 'primary-type': 'Album', 'first-release-date': '1973', 'artist-credit': [{'name': sample['artist']}]}
        with patch.object(catalog, '_mb_json', return_value={'release-groups': [group]}):
            status, _, body = self.post('/api/catalog/search', {'text': sample['title']})
        self.assertEqual(status, 200, body)
        album, = json.loads(body)['albums']
        selection = {k: album[k] for k in ('title', 'artist', 'year', 'source', 'cover')}
        selection.update(albumId=album['id'], deposit='21.50')

        created = self.assert_replays('/api/reservations', {
            'action': 'new_order', 'expectedRevision': 0, 'customer': {'name': '样本客户'},
            'order': {}, 'items': [selection],
        })
        person, = created['people']
        order, = person['orders']
        item, = order['items']
        self.assertEqual({k: item[k] for k in selection}, selection)
        self.assertEqual(item['status'], 'wanted')

        # 样本中已有同名副本。选用固定 NDL 发行资料，绑定保存回执返回的新副本 ID。
        _, candidate, details = seed_samples.barcode_confirmation_sample()
        with patch.object(catalog, 'release_details', return_value=details) as verify:
            result = self.assert_replays('/api/records', {
                **sample, 'artist': album['artist'], 'title': album['title'], 'releaseInfo': details,
                'obi': '带侧标', 'price': '125', 'currency': 'CNY', 'date': '2026-12-05',
            })
        verify.assert_called_once_with(candidate['id'])
        record_id, = result['ids']
        original_ids = {r['id'] for r in baseline['records']}
        self.assertTrue(any(r['title'] == album['title'] for r in baseline['records']))
        self.assertNotIn(record_id, original_ids)
        linked = self.assert_replays('/api/reservations', {
            'action': 'found', 'expectedRevision': created['revision'], 'personId': person['id'],
            'itemId': item['id'], 'recordId': record_id,
        })
        linked_item = linked['people'][0]['orders'][0]['items'][0]
        self.assertEqual((linked_item['id'], linked_item['status'], linked_item['recordId']),
                         (item['id'], 'found', record_id))

        sale_id = self.assert_replays('/api/sales', {
            'ids': [record_id], 'prices': {record_id: '135'}, 'currency': 'CNY', 'date': '2026-12-06',
            'fees': '1', 'postage': '1.50', 'packing': '0.50', 'channel': '私人',
            'address': person['name'], 'reservation': person['id'],
        })['id']
        in_transit = next(s for s in store.state()['sales'] if s['id'] == sale_id)
        self.assertEqual(in_transit['status'], 'shipping')
        self.assert_replays('/api/sale-action', {'action': 'receive', 'id': sale_id, 'date': '2026-12-08'})

        final = store.state()
        records = {r['id']: r for r in final['records']}
        sales = {s['id']: s for s in final['sales']}
        self.assertEqual(set(records), original_ids | {record_id})
        self.assertEqual(set(sales), {s['id'] for s in baseline['sales']} | {sale_id})
        self.assertEqual(records[record_id]['status'], 'sold')
        self.assertEqual(records[record_id]['releaseInfo']['ndlBibId'], details['ndlBibId'])
        delivered_person, = final['settings']['reservations-v1']['people']
        delivered_order, = delivered_person['orders']
        delivered, = delivered_order['items']
        self.assertEqual((delivered_person['id'], delivered_order['id'], delivered['id']),
                         (person['id'], order['id'], item['id']))
        self.assertEqual((delivered['status'], delivered['recordId'], delivered['saleId']),
                         ('delivered', record_id, sale_id))
        sale = sales[sale_id]
        line, = sale['items']
        self.assertEqual((sale['status'], sale['receivedDate']), ('complete', '2026-12-08'))
        self.assertEqual((sale['reservation']['deposit'], sale['gross']), ('21.50', '135.00'))
        self.assertEqual((line['recordId'], line['net'], line['profit']), (record_id, '132.00', '7.00'))
