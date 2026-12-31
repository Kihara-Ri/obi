"""Test browser grant presentation and physical edition fallback independently."""
import unittest
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit

from domain import ValidationError
from mcp_fixture import McpCase
from oauth_fixture import OAuthFixture
from server import mcp_tools
from server.auth.oauth_protocol import SCOPES


class WebClient(OAuthFixture, unittest.TestCase):
    callback = 'https://chatgpt.com/connector_platform_oauth_redirect'

    def test_native_picker_on_browser_grant(self):
        handle = self.start('mcp:connect')[2]['Location'].split('#request=')[1]
        detail = self.http('/api/oauth/consent?request=' + handle, owner=True)[1]
        result = self.http('/api/oauth/consent', dict(request=handle, csrf=detail['csrf'],
                           decision='remember', scopes=list(SCOPES)), owner=True, origin=self.origin)[1]
        token = self.exchange(parse_qs(urlsplit(result['redirect']).query)['code'][0])[1]['access_token']
        desc = self.mcp(token, 'initialize')[1]['result']
        self.assertIn('原生选项框', desc['instructions'])
        self.assertIn('个人卖家', desc['instructions'])
        tools = {t['name']:t for t in self.mcp(token)[1]['result']['tools']}
        self.assertEqual(set(tools), set(mcp_tools.BY_NAME))
        schema = tools['correct_record_metadata']['inputSchema']
        self.assertNotIn('anyOf', schema)
        self.assertEqual(set(schema['properties']), {'id', 'revision', 'title', 'catalogNumber'})
        self.assertIn('album.evidence', tools['record_purchases']['description'])

        item = tools['record_purchases']['inputSchema']['properties']['input']['properties']['items']['items']
        album = item['properties']['album']['properties']
        self.assertEqual(album['obi']['enum'], ['带侧标', '无侧标', '原无侧标'])
        self.assertIn('JP', album['countryOverride']['description'])
        for key in ('save_listing_copy', 'manage_sale', 'show_choices', 'choose_wanted_target', 'show_find'):
            self.assertNotIn('_meta', tools[key])
            self.assertIn('原生选项框', tools[key]['description'])
            self.assertIn('resourceUri', mcp_tools.describe(mcp_tools.BY_NAME[key])['_meta']['ui'])
        self.assertEqual(tools['withdraw_wanted']['_meta']['ui']['visibility'], ['app'])


    def test_missing_evidence(self):
        from server.mcp.mcp_editions import edition
        with self.assertRaisesRegex(ValidationError, '缺少 pendingRelease.*多出 title'):
            edition(None, None, dict(pendingRelease='1', evidence={'title':'实物'}), {})

class EditionSearch(McpCase):
    def setUp(self):
        super().setUp()
        self.token_ = self.token('catalog', 'catalog:read')
        self.album = dict(artist='Pink Floyd', title='Animals', medium='cd')

    def test_fallback_and_retry(self):
        with patch('server.catalog.release_catalog.ReleaseCatalog.catalog', side_effect=ValidationError('限流')), \
             patch('server.mcp.mcp_catalog_search._discogs_master', return_value=None), \
             patch('server.mcp.mcp_catalog_search.query') as query:
            query.side_effect = [{'albums':[dict(self.album, id='a')]},
                                 {'candidates':[dict(id='discogs-1', releaseInfo={'format':'CD'})]}]
            hit = self.call(self.token_, 'search_editions', self.album)[1]
            self.assertEqual(hit['sources']['groupVersions'], 'found')
            self.assertTrue(hit['candidates'][0]['candidate'])
            query.side_effect = [{'albums':[dict(self.album, artist='Different')]}]
            err = self.call(self.token_, 'search_editions', self.album)[1]
            self.assertEqual(err['code'], 'catalog_unavailable')
            self.assertTrue(err['retryable'])

    def test_no_digital_candidates(self):
        rows = [dict(id='itunes-1'),dict(id='deezer-2'),dict(id='discogs-3',releaseInfo={'format':'CD'})]
        with patch('server.catalog.catalog_queries.lookup_sources', return_value=(rows, {})):
            hit = self.call(self.token_, 'search_editions', dict(barcode='4006381333931'))[1]
            self.assertEqual([x['id'] for x in hit['candidates']], ['discogs-3'])

    def test_barcode_outage_distinct_from_bad_input(self):
        with patch('server.catalog.catalog_queries.lookup_sources', side_effect=ValidationError('发行资料库暂时不可用，请稍后重试')):
            err = self.call(self.token_, 'search_editions', dict(barcode='4006381333931'))[1]
            self.assertEqual(err['code'], 'catalog_unavailable')
            self.assertTrue(err['retryable'])
        bad = self.call(self.token_, 'search_editions', dict(barcode=''))[1]
        self.assertEqual(bad['code'], 'invalid_argument')
