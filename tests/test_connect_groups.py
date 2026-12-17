"""MCP 只请求建立连接时，由所有者选择等级或自定义权限。"""
import unittest
from urllib.parse import parse_qs, urlsplit

from oauth_fixture import OAuthFixture, INVENTORY


class ConnectGroups(OAuthFixture, unittest.TestCase):
    def pending(self, scope='mcp:connect'):
        self.handle = self.start(scope)[2]['Location'].split('#request=')[1]
        detail = self.http('/api/oauth/consent?request=' + self.handle, owner=True)[1]
        self.csrf = detail['csrf']
        return detail['levels']

    def decide(self, scopes):
        return self.http('/api/oauth/consent', dict(request=self.handle, csrf=self.csrf,
                         decision='remember', scopes=scopes), owner=True, origin=self.origin)

    def test_groups(self):
        self.assertEqual([g['id'] for g in self.pending()], ['view','assist','full'])
        for invalid in [['app:ledger'], ['catalog:read'] * 2, 'wanted', [{}], []]:
            self.assertEqual(self.decide(invalid)[0], 400)
        result = self.decide(['reserve:read','catalog:read','reserve:add','reserve:edit'])[1]
        code = parse_qs(urlsplit(result['redirect']).query)['code'][0]
        tokens = self.exchange(code)[1]
        for t in [tokens, self.refresh(tokens['refresh_token'])[1]]:
            bearer = t['access_token']
            tools = self.mcp(bearer)[1]['result']['tools']
            self.assertEqual({tool['name'] for tool in tools}, {'list_wanted', 'list_wanted_targets',
                'choose_wanted_target', 'resolve_albums', 'search_albums', 'get_album_details',
                'prepare_wanted', 'add_wanted', 'edit_wanted', 'search_editions', 'get_edition', 'search_covers', 'show_choices', 'get_operation_receipts'})
            self.assertIn('structuredContent', self.mcp(bearer, 'tools/call', name='list_wanted',
                          arguments={'status': 'open'})[1]['result'])
            self.assertEqual(self.mcp(bearer, 'tools/call', name='record_paid_order')[0], 403)

    def test_explicit_repair_and_complete_tool_set(self):
        from server.mcp_tools import BY_NAME
        for repair in (False, True):
            offered = self.pending()
            chosen = [s for s in offered[2]['scopes'] if repair or s != 'reserve:repair']
            result = self.decide(chosen)[1]
            code = parse_qs(urlsplit(result['redirect']).query)['code'][0]
            tokens = self.exchange(code)[1]
            expected = set(BY_NAME) - (set() if repair else {'repair_wanted_metadata'})
            for grant in [tokens, self.refresh(tokens['refresh_token'])[1]]:
                tools = self.mcp(grant['access_token'])[1]['result']['tools']
                self.assertEqual({t['name'] for t in tools}, expected)

    def test_live_levels(self):
        levels = self.pending()
        assist = levels[1]['scopes']
        url = self.decide(assist)[1]['redirect']
        tokens = self.exchange(parse_qs(urlsplit(url).query)['code'][0])[1]
        token = tokens['access_token']
        names = lambda: {t['name'] for t in self.mcp(token)[1]['result']['tools']}
        self.assertIn('commit_xianyu_sync', names())
        for tool in ['record_paid_order','record_settlement','manage_sale','record_purchases','manage_customer']:
            self.assertNotIn(tool, names())
            self.assertEqual(self.mcp(token,'tools/call',name=tool)[0],403)
        grant = self.http('/api/clients',owner=True)[1]['grants'][0]
        def change(before, after):
            return self.http('/api/clients/scopes',dict(grantId=grant['id'],previous=before,scopes=after),
                             owner=True,origin=self.origin)[0]
        self.assertEqual(change(assist, ['app:ledger']),400)
        view = levels[0]['scopes']
        self.assertEqual(change(assist, view),200)
        self.assertNotIn('commit_xianyu_sync', names())
        self.assertEqual(change(assist, assist),400)
        self.assertEqual(change(view, levels[2]['scopes']),200)
        self.assertIn('record_paid_order', names())
        self.assertEqual(self.http('/api/clients/revoke',dict(grantId=grant['id']),owner=True,origin=self.origin)[0],200)
        self.assertEqual(self.mcp(token)[0],401)

    def test_boundaries(self):
        self.assertEqual(self.pending(INVENTORY), [])
        self.assertEqual(self.decide(['wanted'])[0], 400)
        token = self.exchange(self.approval('mcp:connect')['code'][0])[1]['access_token']
        self.assertEqual(self.mcp(token)[1]['result']['tools'], [])
