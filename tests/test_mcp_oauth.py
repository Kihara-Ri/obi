"""Authorization and resource integration on loopback with the fixed sample library."""
from contextlib import closing
import unittest
from urllib.parse import parse_qs, urlsplit
from unittest.mock import patch

from oauth_fixture import CALLBACK, INVENTORY, OAuthFixture
from server.auth.agent_clients import issue
from server.auth.oauth_store import OAuthStore


class OAuthTests(OAuthFixture, unittest.TestCase):
    def test_discovery_consent_and_inventory_scope(self):
        status, _, h = self.mcp()
        self.assertEqual(status, 401)
        self.assertIn('resource_metadata="' + self.origin, h['WWW-Authenticate'])
        self.assertEqual(self.http('/.well-known/oauth-protected-resource/mcp')[1]['resource'], self.resource)
        self.assertEqual(self.http('/.well-known/oauth-authorization-server')[1]['code_challenge_methods_supported'], ['S256'])
        code = self.approval()['code'][0]
        status, tokens, headers = self.exchange(code)
        self.assertEqual((status, headers['Cache-Control']), (200, 'no-store'))
        token = tokens['access_token']
        self.assertEqual([t['name'] for t in self.mcp(token)[1]['result']['tools']], ['list_domestic_inventory', 'get_xianyu_sync_status', 'show_choices', 'get_operation_receipts'])
        args = {'offset': 0}
        result = self.mcp(token, 'tools/call', name='list_domestic_inventory', arguments=args)[1]['result']['structuredContent']
        copies = result['copies']
        fields = {'id', 'title', 'artist', 'catalogNumber', 'format', 'status', 'listed', 'photoCount', 'photoRevision',
                  'revision', 'location', 'barcode', 'medium', 'label', 'hasSalesCopy'}
        source = [r for r in self.svc.store.state()['records'] if r['status'] == 'domestic']
        self.assertEqual({r['id'] for r in copies}, {r['id'] for r in source})
        self.assertEqual((result['total'], result['nextCursor']), (len(source), None))
        self.assertEqual(result['unlistedCopies'], sum(not r.get('listed') for r in source))
        self.assertTrue(all(r.keys() == fields and (r['status'], r['location']) == ('held', 'domestic') for r in copies))
        self.assertEqual(copies, sorted(copies, key=lambda r: (r['artist'].casefold(), r['title'].casefold(), r['id'])))
        self.assertEqual(next(r for r in copies if r['id'] == self.ids['wywh'])['photoCount'], 2)
        self.assertEqual(self.mcp(token, 'tools/call', name='get_listing_package')[0], 403)
        status, _, headers = self.mcp(token, 'tools/call', name='record_paid_order')
        self.assertEqual(status, 403)
        self.assertRegex(headers['Obi-Receipt-Id'], '^[0-9a-f]{24}$')
        self.assertIn('scope="trading:write"', headers['WWW-Authenticate'])
        manual = issue(self.root, '库存脚本', [INVENTORY])
        http = self.http('/api/inventory/domestic', auth='Bearer ' + manual)[1]
        raw = http['copies']
        self.assertEqual(([c['id'] for c in raw], http['totalCopies']), ([c['id'] for c in copies], result['total']))
        self.assertEqual(self.http('/api/inventory/domestic', auth='Bearer ' + token)[0], 401)
        with patch('server.inventory.domestic_inventory.PAGE_SIZE', 2), patch('server.inventory.domestic_inventory.MCP_PAGE_SIZE', 2):
            page = self.http('/api/inventory/domestic', auth='Bearer ' + manual)[1]
            self.assertEqual((page['copies'], page['nextOffset']), (raw[:2], 2))
            self.assertEqual(self.http('/api/inventory/domestic?offset=2', auth='Bearer ' + manual)[1]['copies'], raw[2:4])
            seen, cursor = [], None          # MCP 按 nextCursor 翻完全部
            while True:
                page = self.mcp(token, 'tools/call', name='list_domestic_inventory',
                                arguments={'cursor': cursor} if cursor else {})[1]['result']['structuredContent']
                seen += [c['id'] for c in page['copies']]
                cursor = page['nextCursor']
                if cursor is None:
                    break
            self.assertEqual(seen, [c['id'] for c in copies])
            bad = self.mcp(token, 'tools/call', name='list_domestic_inventory', arguments={'cursor': 'nope'})[1]['result']
            self.assertEqual(bad['structuredContent']['code'], 'invalid_cursor')
        self.assertEqual(self.http('/api/listing/agent/package', auth='Bearer ' + manual)[0], 404)
        listing = issue(self.root, '上架脚本', ['listing:read'])
        self.assertEqual(self.http('/api/inventory/domestic', auth='Bearer ' + listing)[0], 403)
        for query in ('?offset=', '?offset=-1', '?offset=0&offset=1', '?q='):
            self.assertEqual(self.http('/api/inventory/domestic' + query, auth='Bearer ' + manual)[0], 400)
        shipment = self.svc.store.ship({'ids': [self.ids['dsotm-en']], 'currency': 'CNY', 'cost': '2',
                                        'date': '2026-09-01', 'method': '示例运输'})
        self.svc.store.shipment_action({'id': shipment['id'], 'action': 'arrive', 'date': '2026-09-02'})
        after = self.http('/api/inventory/domestic', auth='Bearer ' + manual)[1]['copies']
        self.assertEqual({r['id'] for r in after if r['title'] == 'The Dark Side of the Moon'},
                         {self.ids['dsotm-jp'], self.ids['dsotm-en']})
        self.assertEqual(self.exchange(code)[1]['error'], 'invalid_grant')
        self.assertEqual(self.mcp(token)[0], 401)

    def test_deny_csrf_pkce_redirect_and_resource(self):
        self.assertEqual(self.approval(decision='deny')['error'], ['access_denied'])
        status, _, h = self.start(redirect_uri='https://example.test/different')
        self.assertEqual(status, 400)
        self.assertNotIn('Location', h)
        for kwargs, code in [({'scopes': 'made:up'}, 'invalid_scope'), ({'resource': 'https://example.test/mcp'}, 'invalid_target'),
                             ({'code_challenge_method': 'plain'}, 'invalid_request')]:
            location = self.start(**kwargs)[2]['Location']
            self.assertEqual(parse_qs(urlsplit(location).query)['error'], [code])
        handle = self.start()[2]['Location'].split('#request=')[1]
        path = '/api/oauth/consent?request=' + handle
        self.assertEqual(self.http(path)[0], 401)
        detail = self.http(path, owner=True)[1]
        self.assertFalse(detail['suggestRemember'])
        csrf = detail['csrf']
        body = {'request': handle, 'csrf': csrf, 'decision': 'once'}
        self.assertEqual(self.http('/api/oauth/consent', body, owner=True, origin='https://example.test')[0], 403)
        self.assertEqual(self.http('/api/oauth/consent', {**body, 'csrf': 'bad'}, owner=True, origin=self.origin)[0], 403)
        code = self.approval()['code'][0]
        for kwargs, expected in [({'resource': 'https://example.test/mcp'}, 'invalid_target'),
                                 ({'code_verifier': 'x' * 48}, 'invalid_grant'), ({'client_id': self.register()}, 'invalid_grant'),
                                 ({'redirect_uri': CALLBACK + '/extra'}, 'invalid_grant')]:
            self.assertEqual(self.exchange(code, **kwargs)[1]['error'], expected)
        self.now += 91
        self.assertEqual(self.exchange(code)[1]['error'], 'invalid_grant')

    def test_required_resource_and_client_revocation(self):
        _, _, headers = self.start(resource=None)
        self.assertEqual(parse_qs(urlsplit(headers['Location']).query).get('error'), ['invalid_target'])
        code = self.approval()['code'][0]
        self.assertEqual(self.exchange(code, resource=None)[:2], (400, {'error': 'invalid_target'}))
        status, tokens, _ = self.exchange(code)
        self.assertEqual(status, 200, tokens)
        refresh = tokens['refresh_token']
        access = tokens['access_token']
        self.assertEqual(self.refresh(refresh, resource=None)[:2], (400, {'error': 'invalid_target'}))
        other = {'client_id': self.register(), 'token': refresh}
        self.assertEqual(self.http('/oauth/revoke', other, form=True)[0], 200)
        self.assertEqual(self.mcp(access)[0], 200)
        owner = {'client_id': self.client, 'token': refresh}
        self.assertEqual(self.http('/oauth/revoke', owner, form=True)[0], 200)
        self.assertEqual(self.mcp(access)[0], 401)
        self.assertEqual(self.refresh(refresh)[1]['error'], 'invalid_grant')

    def test_renewal_step_up_session_expiry_and_revocation(self):
        once = self.exchange(self.approval(decision='once')['code'][0])[1]
        self.assertNotIn('refresh_token', once)
        initial = self.exchange(self.approval()['code'][0])[1]
        self.svc.oauth = OAuthStore(self.svc.auth, clock=lambda: self.now)
        self.assertEqual(self.mcp(initial['access_token'], 'initialize', protocolVersion='2025-11-25')[0], 200)
        self.now += initial['expires_in'] + 1
        self.assertEqual(self.mcp(once['access_token'])[0], 401)
        self.assertEqual(self.mcp(initial['access_token'])[0], 401)
        self.assertEqual(self.refresh(initial['refresh_token'], scope='trading:write')[1]['error'], 'invalid_scope')
        rotated = self.refresh(initial['refresh_token'])[1]  # Independent client HTTP request, no owner cookie.
        self.assertEqual(self.mcp(rotated['access_token'])[0], 200)
        expanded = self.exchange(self.approval(INVENTORY + ' listing:read')['code'][0])[1]
        self.assertEqual(rotated['scope'], INVENTORY)
        self.assertIn('listing:read', expanded['scope'])
        call = self.mcp(expanded['access_token'], 'tools/call', name='get_listing_package',
                        arguments={'id': self.ids['wywh']})[1]['result']['structuredContent']
        zip_path = urlsplit(call['download']['url'])
        path = zip_path.path + '?' + zip_path.query
        self.assertEqual(self.http(path)[0], 200)
        grants = self.http('/api/oauth/grants', owner=True)[1]['grants']
        grant = next(g for g in grants if 'listing:read' in g['scopes'])
        self.http('/api/oauth/grants/revoke', {'id': grant['id']}, owner=True, origin=self.origin)
        self.assertEqual(self.http(path)[0], 403)
        self.assertEqual(self.refresh(expanded['refresh_token'])[1]['error'], 'invalid_grant')
        self.assertEqual(self.refresh(initial['refresh_token'])[1]['error'], 'invalid_grant')
        self.assertEqual(self.mcp(rotated['access_token'])[0], 401)  # Rotation replay revoked this family.

    def test_copy_correction_has_dedicated_oauth_and_renews_without_owner_cookie(self):
        scope = 'record:correct'
        tool = 'correct_record_metadata'
        rid = self.ids['wywh']
        with closing(self.svc.store.connect()) as db:
            old = self.svc.store.get(db, 'records', rid)
        body = {'id': rid, 'revision': old['revision'], 'title': '示例更正标题'}
        route = '/api/records/correction'
        self.assertEqual(self.http(route, body)[0], 401)
        self.assertEqual(self.approval(scope, decision='deny')['error'], ['access_denied'])
        tokens = {key: self.exchange(self.approval(key)['code'][0])[1]
                  for key in (INVENTORY, 'trading:write', scope)}
        for key in (INVENTORY, 'trading:write'):
            blocked = self.mcp(tokens[key]['access_token'], 'tools/call', name=tool, arguments=body)
            self.assertEqual(blocked[0], 403)
            self.assertIn('scope="record:correct"', blocked[2]['WWW-Authenticate'])
        issue(self.root, '兼容令牌', [scope])   # 手工令牌也能单独申请更正权限

        access = tokens[scope]['access_token']
        bearer = 'Bearer ' + access
        self.assertEqual(self.http(route, body, auth=bearer)[0], 401)
        self.assertEqual(self.http('/api/state', auth=bearer)[0], 401)
        self.assertEqual(self.mcp(access, 'tools/call', name='record_paid_order')[0], 403)
        self.assertEqual([t['name'] for t in self.mcp(access)[1]['result']['tools']], ['find_copies', tool, 'show_choices', 'get_operation_receipts'])
        first = self.mcp(access, 'tools/call', name=tool, arguments=body)[1]['result']['structuredContent']
        self.assertEqual(first, {**body, 'revision': old['revision'] + 1, 'changed': True})
        self.assertEqual(self.http(route, body, owner=True)[0], 409)
        self.assertTrue(self.mcp(access, 'tools/call', name=tool,
                                 arguments={**body, 'revision': first['revision'], 'status': 'sold'})[1]['result']['isError'])

        self.now += tokens[scope]['expires_in'] + 1
        self.assertEqual(self.mcp(access)[0], 401)
        refresh = tokens[scope]['refresh_token']
        self.assertEqual(self.refresh(refresh, scope=scope + ' trading:write')[1]['error'], 'invalid_scope')
        new_tokens = self.refresh(refresh)[1]
        self.assertEqual(new_tokens['scope'], scope)
        new_access = new_tokens['access_token']
        args = {'id': rid, 'revision': first['revision'], 'catalogNumber': 'SAMPLE-02'}
        second = self.mcp(new_access, 'tools/call', name=tool, arguments=args)[1]['result']['structuredContent']
        self.assertEqual(second, {**args, 'revision': first['revision'] + 1, 'changed': True})
        with closing(self.svc.store.connect()) as db:
            after = self.svc.store.get(db, 'records', rid)
        self.assertEqual(after, {**old, 'title': first['title'], 'revision': second['revision'],
                                 'releaseInfo': {**old['releaseInfo'], 'catalogNumber': 'SAMPLE-02'}})
        grants = self.http('/api/oauth/grants', owner=True)[1]['grants']
        correction = next(g for g in grants if g['scopes'] == [scope])
        self.http('/api/oauth/grants/revoke', {'id': correction['id']}, owner=True, origin=self.origin)
        self.assertEqual(self.mcp(new_access)[0], 401)
        self.assertEqual(self.refresh(new_tokens['refresh_token'])[1]['error'], 'invalid_grant')
