"""iOS P0 端到端：应用令牌 + 操作标识写入 + 增量同步，三块拼在一起的行为。"""
from contextlib import closing
from http.client import HTTPConnection
import json
import unittest
from urllib.parse import quote
from uuid import uuid4

from oauth_fixture import OAuthFixture

CLIENT_NAME = 'Obi iPhone 示例'


class IosP0FlowTests(OAuthFixture, unittest.TestCase):
    public_origin = 'https://obi.example.test'
    callback = 'io.github.example.obi:/oauth'

    def setUp(self):
        super().setUp()
        self.resource = self.origin + '/api'
        self.client = self.register(client_name=CLIENT_NAME)
        self.svc.shops = None
        self.svc.artists = None
        status, tokens, _ = self.exchange(self.approval('app:ledger')['code'][0])
        self.assertEqual(status, 200, tokens)
        self.auth = 'Bearer ' + tokens['access_token']

    def call(self, path, body=None, **extra):
        headers = {'Host': 'obi.example.test', 'Authorization': self.auth, **extra}
        data = None
        if body is not None:
            headers['Content-Type'] = 'application/json'
            data = json.dumps(body, ensure_ascii=False).encode()
        with closing(HTTPConnection('127.0.0.1', self.port, timeout=5)) as conn:
            conn.request('GET' if data is None else 'POST', path, data, headers)
            r = conn.getresponse()
            raw = r.read()
            return r.status, json.loads(raw) if raw else None, dict(r.getheaders())

    def pull(self, cursor=None):
        status, body, _ = self.call('/api/sync/changes' + (f'?since={quote(cursor)}' if cursor else ''))
        self.assertEqual(status, 200, body)
        return body

    def test_phone_write_is_applied_once_and_arrives_as_delta(self):
        health = self.call('/api/health')[1]
        self.assertEqual(health['apiLevel'], 1)

        first = self.pull()
        self.assertTrue(first['reset'])
        copy = next(row for row in first['put']['records'] if row['id'] == self.ids['wywh'])
        audits = len(self.svc.store.backup()['audit'])

        key = str(uuid4())
        body = {'id': copy['id'], 'revision': copy['revision'], 'note': '手机离线时写的备注'}
        status, result, headers = self.call('/api/records', body, **{'Idempotency-Key': key})
        self.assertEqual(status, 200, result)
        self.assertNotIn('Idempotent-Replay', headers)

        # 回复丢失后用同一标识重发：原样重放，账本只改一次。
        status, replay, headers = self.call('/api/records', body, **{'Idempotency-Key': key.upper()})
        self.assertEqual((status, replay), (200, result))
        self.assertEqual(headers.get('Idempotent-Replay'), 'true')
        audit = self.svc.store.backup()['audit']
        self.assertEqual(len(audit), audits + 1)
        self.assertEqual(json.loads(audit[-1]['data'])['via'], 'iPhone · ' + CLIENT_NAME)

        delta = self.pull(first['cursor'])
        self.assertFalse(delta['reset'])
        self.assertEqual([row['id'] for row in delta['put']['records']], [copy['id']])
        self.assertEqual(delta['put']['records'][0]['note'], '手机离线时写的备注')
        self.assertEqual(delta['put']['records'][0]['revision'], copy['revision'] + 1)
        self.assertEqual((delta['put']['sales'], delta['put']['shipments']), ([], []))

        # 没有新写入时增量为空，ETag 不变可回 304。
        again = self.pull(delta['cursor'])
        self.assertEqual(again['put']['records'], [])
        etag = self.call('/api/sync/changes?since=' + quote(delta['cursor']))[2]['ETag']
        status, _, _ = self.call('/api/sync/changes?since=' + quote(delta['cursor']), **{'If-None-Match': etag})
        self.assertEqual(status, 304)

    def test_mcp_token_cannot_sync(self):
        status, _, _ = self.call('/api/sync/changes', Authorization='Bearer ' + 'x' * 43)
        self.assertEqual(status, 401)


if __name__ == '__main__':
    unittest.main()
