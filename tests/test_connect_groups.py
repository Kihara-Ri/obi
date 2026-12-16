"""MCP 只请求建立连接时，由所有者明确选择业务组。"""
import unittest
from urllib.parse import parse_qs, urlsplit

from oauth_fixture import OAuthFixture, INVENTORY


class ConnectGroups(OAuthFixture, unittest.TestCase):
    def pending(self, scope='mcp:connect'):
        self.handle = self.start(scope)[2]['Location'].split('#request=')[1]
        detail = self.http('/api/oauth/consent?request=' + self.handle, owner=True)[1]
        self.csrf = detail['csrf']
        return detail['groups']

    def decide(self, groups):
        return self.http('/api/oauth/consent', dict(request=self.handle, csrf=self.csrf,
                         decision='remember', groups=groups), owner=True, origin=self.origin)

    def test_groups(self):
        self.assertEqual([g['id'] for g in self.pending()], ['wanted', 'inventory', 'analysis', 'trading'])
        for invalid in [['reserve:write'], ['wanted', 'wanted'], 'wanted', [{}]]:
            self.assertEqual(self.decide(invalid)[0], 400)
        result = self.decide(['wanted'])[1]
        code = parse_qs(urlsplit(result['redirect']).query)['code'][0]
        tokens = self.exchange(code)[1]
        for t in [tokens, self.refresh(tokens['refresh_token'])[1]]:
            bearer = t['access_token']
            tools = self.mcp(bearer)[1]['result']['tools']
            self.assertEqual({tool['name'] for tool in tools}, {'list_wanted', 'list_wanted_targets',
                'choose_wanted_target', 'resolve_albums', 'search_albums', 'get_album_details',
                'prepare_wanted', 'add_wanted', 'edit_wanted'})
            self.assertIn('structuredContent', self.mcp(bearer, 'tools/call', name='list_wanted',
                          arguments={'status': 'open'})[1]['result'])
            self.assertEqual(self.mcp(bearer, 'tools/call', name='record_paid_order')[0], 403)

    def test_boundaries(self):
        self.assertEqual(self.pending(INVENTORY), [])
        self.assertEqual(self.decide(['wanted'])[0], 400)
        token = self.exchange(self.approval('mcp:connect')['code'][0])[1]['access_token']
        self.assertEqual(self.mcp(token)[1]['result']['tools'], [])
