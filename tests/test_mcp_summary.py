"""调用摘要要说清哪张唱片和结果，且不进活动记录。"""
import json

from mcp_fixture import McpCase
from server.auth.oauth_device import LIBRARY


class SummaryTests(McpCase):
    def setUp(self):
        super().setUp()
        self.enable_reviews()
        self.rid = self.ids['lift-fists']
        self.complete(self.rid, self.ids['red'])
        self.t = self.token('library', *LIBRARY.split())

    def ask(self, name, token=None, **args):
        reply, data = self.call(token or self.t, name, args)
        summary = reply['_meta'].get('obi/summary')
        self.assertEqual(summary, json.loads(reply['content'][1]['text']).get('summary'))
        return summary, data

    def test_names_the_record_at_each_step(self):
        summary, package = self.ask('get_listing_package', id=self.rid, photos=False)
        album = package['facts']['album']
        name = f"《{album['title']}》 {album['artist']}"
        self.assertEqual(summary['subject'], name)
        self.assertEqual([f['label'] for f in summary['fields']], ['版本', '照片', '文案', '上架'])
        self.assertEqual(summary['fields'][2]['value'], '还没写')
        draft = dict(id=self.rid, revision=package['revision'], title='标题', body='正文')
        summary, plan = self.ask('save_listing_copy', input=draft)
        self.assertEqual(summary, dict(subject=name, fields=[], note='只是预览，还没写入'))
        self.approve(plan['plan'])
        self.assertEqual(self.ask('save_listing_copy', plan=plan['plan'])[0],
                         dict(subject=name, fields=[], note='已保存，内容核对无误'))
        self.assertEqual(self.ask('get_listing_package', id=self.rid, photos=False)[0]['fields'][2]['value'], '已写好')
        self.assertNotIn(album['title'].encode(), self.server.RequestHandlerClass.services.journal.path.read_bytes())

    def test_lists_and_errors(self):
        summary, data = self.ask('inspect_copies')
        self.assertGreater(data['total'], 3)
        self.assertTrue(summary['subject'].endswith(f"等 {data['total']} 项"))
        self.assertEqual(self.ask('inspect_copies', q='绝不存在的唱片')[0], dict(subject='', fields=[], note='没有找到'))
        summary, data = self.ask('get_listing_package', id='0' * 32)
        self.assertEqual(summary, dict(subject='', fields=[], note=data['message']))
