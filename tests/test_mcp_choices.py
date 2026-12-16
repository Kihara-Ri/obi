"""Choice cards have no authority to commit an answer or read the ledger."""
from mcp_fixture import McpCase
from server.mcp_apps import CARD


class Choices(McpCase):
    def test_render_only(self):
        token = self.token('只读', 'catalog:read')
        args = dict(question='下一步做什么？', options=[dict(label='继续找货'), dict(label='加入清单')])
        tool = next(t for t in self.rpc(token,'tools/list')['result']['tools'] if t['name']=='show_choices')
        self.assertTrue(tool['annotations']['readOnlyHint'])
        self.assertEqual(tool['_meta']['ui']['resourceUri'], CARD)
        first = self.call(token,'show_choices',args)[1]
        self.assertTrue(first['pending'])
        self.assertNotIn('selected',first)
        self.assertEqual(first['options'],args['options'])
        self.assertNotEqual(first['choiceId'],self.call(token,'show_choices',args)[1]['choiceId'])
        for invalid in (dict(args,plan='forged'),dict(args,options=[]),dict(args,multiple=1),
                        dict(args,options=[dict(label='a',tool='add_wanted')]),dict(args,options=[{'label':'a'}]*2)):
            self.assertTrue(self.call(token,'show_choices',invalid)[0]['isError'])
        self.assertEqual(self.call(token,'manage_sale',{'plan':first['choiceId']})[1]['code'],'insufficient_scope')

    def test_review_is_preview(self):
        token = self.token('文案','listing:read','copy:write')
        args = dict(id=self.ids['lift-fists'],photos=False)
        before = self.call(token,'get_listing_package',args)[1]
        draft = dict(id=args['id'],revision=before['revision'],title='样本',body='测试正文')
        review = self.call(token,'save_listing_copy',dict(input=draft))[1]
        self.assertEqual((review['view'], review['operation'], review['input']), ('review','save_listing_copy',draft))
        self.assertFalse(review['committed'])
        self.assertEqual(self.call(token,'get_listing_package',args)[1]['revision'],before['revision'])
