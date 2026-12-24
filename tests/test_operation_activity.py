"""统一审计、独立审批与连接隔离。只使用合成账本和本地 HTTP。"""
import json
import time
from unittest.mock import patch

from mcp_fixture import McpCase
from server.activity import Journal


class ActivityTests(McpCase):
    def setUp(self):
        super().setUp()
        self.enable_reviews()
        self.svc = self.server.RequestHandlerClass.services
        self.token_a = self.token('A', 'listing:read', 'copy:write')
        self.rid = self.ids['lift-fists']

    def owner_request(self, path='activity', body=None, status=200):
        code, raw, headers = self.http('POST' if body else 'GET', '/api/clients/' + path, body, headers=self.owner)
        self.assertEqual(code, status, raw[:120])
        self.assertEqual(headers['Cache-Control'], 'no-store')
        return json.loads(raw)

    def package(self, token):
        return self.call(token, 'get_listing_package', dict(id=self.rid, photos=False))[1]

    def preview(self):
        record = self.package(self.token_a)
        args = dict(id=self.rid, revision=record['revision'], title='保密标题', body='保密文案')
        result, preview = self.call(self.token_a, 'save_listing_copy', dict(input=args))
        self.assertFalse(result['isError'], preview)
        return preview['plan']

    def test_read_preview_owner_commit_verify_replay(self):
        other = self.token('B', 'listing:read', 'copy:write')
        before = self.package(other)
        draft = dict(id=self.rid, revision=before['revision'], title='标题', body='文案')
        save = 'save_listing_copy'
        self.assertIn('get_listing_package', self.call(self.token_a, save, dict(input=draft))[1]['message'])
        plan = self.preview()
        self.assertTrue(self.call(self.token_a, save, dict(plan=plan))[0]['isError'])
        page = self.owner_request()
        self.assertNotIn(plan, json.dumps(page))
        item = page['pending'][0]
        self.assertIn('保密标题', item['summary'])
        decision = dict(id=item['id'], decision='allow')
        self.assertEqual(self.http('POST', '/api/clients/review', decision, self.token_a)[0], 401)
        self.assertEqual(self.http('GET', '/api/clients/activity', token=self.token_a)[0], 401)
        self.assertNotIn('salesCopy', self.package(other))
        self.owner_request('review', decision)
        self.owner_request('review', decision, status=400)
        self.assertTrue(self.call(other, save, dict(plan=plan))[0]['isError'])
        self.assertTrue(self.call(self.token_a, save, dict(plan=plan, input=draft))[0]['isError'])
        receipt = self.call(self.token_a, save, dict(plan=plan))[1]
        self.assertTrue(receipt['verified'])
        self.assertEqual(self.call(self.token_a, save, dict(plan=plan))[1], receipt)
        current = self.package(other)
        self.assertEqual(current['revision'], before['revision'] + 1)
        self.assertEqual(current['salesCopy']['body'], '保密文案')
        items = self.owner_request('activity?connection=client%3AA')['items']
        self.assertTrue(all(row['actor'] == 'A' for row in items))
        self.assertTrue({'已提交','回放','已预览','已拦截'} <= {e['outcome'] for e in items})
        raw = self.svc.journal.path.read_bytes()
        for text in ('保密文案','保密标题',plan,self.token_a,item['id'], self.owner['Cookie']):
            self.assertNotIn(json.dumps(text)[1:-1].encode(), raw)

    def test_decline_and_expiry(self):
        plan = self.preview()
        pending = self.owner_request()['pending'][0]
        self.owner_request('review', dict(id=pending['id'], decision='deny'))
        self.assertTrue(self.call(self.token_a, 'save_listing_copy', dict(plan=plan))[0]['isError'])
        second = self.preview()
        self.approve(second)
        with patch('server.operations.operation_refs.time.time', return_value=time.time() + 601):
            self.assertTrue(self.call(self.token_a, 'save_listing_copy', dict(plan=second))[0]['isError'])
        self.assertNotIn('salesCopy', self.package(self.token_a))

    def test_manual_mcp_only_and_api(self):
        token = self.owner_request('issue', dict(name='only', scopes=['inventory:read']))['token']
        route = '/api/inventory/domestic'
        self.assertEqual(self.http('GET', route, token=token)[0], 403)
        self.assertFalse(self.call(token,'list_domestic_inventory',{})[0]['isError'])
        self.assertTrue(self.call(token,'get_listing_package',dict(id=self.rid))[0]['isError'])
        rotated = self.owner_request('rotate', dict(name='only'))['token']
        self.assertEqual(self.http('GET', route, token=rotated)[0], 403)
        self.assertEqual(self.http('GET', route, token=self.token('service', 'inventory:read'))[0], 200)
        entries = self.owner_request()['items']
        self.assertTrue({('API','拒绝'),('API','成功'),('MCP','拒绝'),('MCP','成功'),('网页','成功')}
                        <= {(r['source'], r['outcome']) for r in entries})

    def test_paging_and_restart(self):
        journal = self.svc.journal
        for i in range(21):
            journal.system('合成操作' + str(i))
        first = self.owner_request()
        second = self.owner_request('activity?before=' + first['next'])
        self.assertEqual(len(first['items']), 15)
        self.assertFalse({i['id'] for i in first['items']} & {i['id'] for i in second['items']})
        self.assertEqual(Journal(journal.path.parent).page()['items'], first['items'])
