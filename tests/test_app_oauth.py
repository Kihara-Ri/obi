"""iOS 授权、账本 HTTP 鉴权、审计和授权生命周期回归。"""
from contextlib import closing
from http.client import HTTPConnection
import json
import unittest
from urllib.parse import parse_qs, urlsplit

from oauth_fixture import CALLBACK, INVENTORY, OAuthFixture
from server.auth.agent_clients import SCOPES, issue

APP_SCOPE = 'app:ledger'
APP_METADATA = '/.well-known/oauth-protected-resource/api'
CLIENT_NAME = 'Obi iPhone 示例'


class AppOAuthTests(OAuthFixture, unittest.TestCase):
    public_origin = 'https://obi.example.test'
    callback = 'io.github.example.obi:/oauth?platform=iOS%2Btest'

    def setUp(self):
        super().setUp()
        self.mcp_resource = self.resource
        self.resource = self.origin + '/api'
        self.client = self.register(client_name=CLIENT_NAME)
        self.svc.shops = None
        self.svc.artists = None

    def tokens(self):
        status, tokens, _ = self.exchange(self.approval(APP_SCOPE)['code'][0])
        self.assertEqual(status, 200, tokens)
        self.assertEqual(tokens['scope'], APP_SCOPE)
        return tokens

    def bearer(self, tokens):
        return 'Bearer ' + tokens['access_token']

    def assert_invalid(self, result):
        status, _, headers = result
        self.assertEqual(status, 401)
        challenge = headers['WWW-Authenticate']
        self.assertIn('error="invalid_token"', challenge)
        self.assertIn(f'resource_metadata="{self.origin + APP_METADATA}"', challenge)

    def test_discovery_consent_and_exact_callback(self):
        status, metadata, _ = self.http(APP_METADATA)
        self.assertEqual(status, 200)
        self.assertEqual(metadata['resource'], self.resource)
        self.assertEqual(metadata['scopes_supported'], [APP_SCOPE])
        self.assertEqual(metadata['authorization_servers'], [self.origin])
        self.assertIn(APP_SCOPE, self.http('/.well-known/oauth-authorization-server')[1]['scopes_supported'])
        self.assertNotIn(APP_SCOPE, SCOPES)
        status, _, headers = self.start(APP_SCOPE, redirect_uri=self.callback.replace('%2B', '%2b'))
        self.assertEqual(status, 400)
        self.assertNotIn('Location', headers)
        _, _, headers = self.start(APP_SCOPE, resource=None)
        self.assertEqual(parse_qs(urlsplit(headers['Location']).query)['error'], ['invalid_target'])
        handle = self.start(APP_SCOPE)[2]['Location'].split('#request=')[1]
        path = '/api/oauth/consent?request=' + handle
        self.assertEqual(self.http(path)[0], 401)
        detail = self.http(path, owner=True)[1]
        self.assertEqual((detail['name'], detail['redirectUri']), (CLIENT_NAME, self.callback))
        self.assertTrue(detail['suggestRemember'])
        self.assertEqual(detail['scopes'], [{'id': APP_SCOPE, 'write': True, 'label': '完整使用账本',
            'effect': '这台设备上的 Obi 应用可以像网页登录一样查看和修改全部账本数据。'}])
        body = {'request': handle, 'csrf': detail['csrf'], 'decision': 'remember'}
        self.assertEqual(self.http('/api/oauth/consent', body, origin=self.origin)[0], 403)
        status, result, _ = self.http('/api/oauth/consent', body, owner=True, origin=self.origin)
        self.assertEqual(status, 200)
        self.assertTrue(result['redirect'].startswith(self.callback + '&'))
        params = parse_qs(urlsplit(result['redirect']).query)
        self.assertEqual((params['iss'], params['state']), ([self.origin], ['fixture-state']))
        code = params['code'][0]
        for changes in ({'redirect_uri': self.callback + 'a'}, {'code_verifier': 'x' * 48},
                        {'resource': self.mcp_resource}):
            self.assertEqual(self.exchange(code, **changes)[1]['error'], 'invalid_grant')
        self.assertEqual(self.exchange(code, resource=None)[:2], (400, {'error': 'invalid_target'}))
        self.assertEqual(self.exchange(code)[0], 200)
        self.assertEqual(self.approval(APP_SCOPE, decision='deny')['error'], ['access_denied'])

    def test_invalid_private_callbacks(self):
        bad = ('javascript:/oauth', 'data:/oauth', 'file:/oauth', 'http:/oauth', 'https:/oauth',
               'http://example.test/oauth', 'obi:/oauth', 'Io.github.example.obi:/oauth',
               'io.-example:/oauth', 'io-.example:/oauth', 'io..example:/oauth', 'io.example_obi:/oauth',
               'io.example.obi://oauth', 'io.example.obi:oauth', 'io.example.obi:/',
               'io.example.obi:/oauth#', 'io.example.obi:/o auth', 'io.example.obi:/o%xoauth',
               'io.example.obi:/oauth?%63ode=x', 'io.example.obi:/' + 'a' * 2048)
        for uri in bad:
            with self.subTest(uri=uri[:70]):
                status, body, _ = self.http('/oauth/register', {'redirect_uris': [uri], 'application_type': 'native'})
                self.assertEqual((status, body['error']), (400, 'invalid_redirect_uri'))
        for app in ({'application_type': 'web'}, {}):
            status, _, _ = self.http('/oauth/register', {'redirect_uris': [self.callback], **app})
            self.assertEqual(status, 400)
        self.register(application_type='web', redirect_uris=['https://example.test/oauth'])
        self.register(redirect_uris=[CALLBACK])

    def test_resource_scope_and_route_boundaries(self):
        for scope, resource in ((APP_SCOPE, self.mcp_resource), (INVENTORY, self.resource),
                                (APP_SCOPE + ' ' + INVENTORY, self.resource), ('', self.resource)):
            _, _, headers = self.start(scope, resource=resource)
            self.assertEqual(parse_qs(urlsplit(headers['Location']).query)['error'], ['invalid_scope'])
        app = self.tokens()
        bearer = self.bearer(app)
        mcp_code = self.approval(INVENTORY, resource=self.mcp_resource)['code'][0]
        mcp = self.exchange(mcp_code, resource=self.mcp_resource)[1]
        self.assert_invalid(self.http('/api/state', auth=self.bearer(mcp)))
        self.assertEqual(self.mcp(app['access_token'])[0], 401)
        manual = issue(self.root, '库存脚本', [INVENTORY])
        self.assert_invalid(self.http('/api/state', auth='Bearer ' + manual))
        self.assertEqual(self.http('/api/inventory/domestic', auth=bearer)[0], 401)
        self.assertEqual(self.http('/api/state', auth='Bearer ' + app['refresh_token'])[0], 401)
        self.assertEqual(self.http('/', auth=bearer)[2]['Location'], '/login')
        self.assertEqual(self.http('/api/health', auth='Bearer invalid')[0], 200)
        self.assertEqual(self.http('/api/oauth/grants', auth=bearer)[0], 401)
        self.assertEqual(self.http('/api/state', auth=bearer, origin='https://other.example.test')[0], 403)

    def test_bearer_state_photos_upload_and_write_audit(self):
        bearer = self.bearer(self.tokens())
        status, state, _ = self.http('/api/state', auth=bearer)
        self.assertEqual(status, 200)
        copy = next(row for row in state['records'] if row['id'] == self.ids['wywh'])
        path = f"/api/photo/{copy['id']}/0"
        status, raw, _ = self.http(path, auth=bearer)
        self.assertEqual(status, 200)
        self.assertTrue(raw.startswith(b'\x89PNG'))
        self.assertEqual(self.http(path)[0], 401)
        self.assertEqual(self.http('/api/cover/' + '0' * 16 + '.png', auth=bearer)[0], 404)
        upload = '/api/photos/stage?token=' + 'd' * 32
        self.assert_invalid(self.http(upload, raw, owner=True, auth='Bearer invalid'))
        self.assertEqual(self.http(upload, raw, auth=bearer)[0], 200)

        body = {'id': copy['id'], 'revision': copy['revision'], 'note': '示例手机更新'}
        with closing(HTTPConnection('127.0.0.1', self.port, timeout=5)) as connection:
            self.assert_invalid(self.http('/api/records', body, auth='Bearer invalid', owner=True, connection=connection))
            self.assert_invalid(self.http('/api/state', auth='Bearer', owner=True, connection=connection))
            status, result, _ = self.http('/api/records', body, auth=bearer, connection=connection)
            self.assertEqual(status, 200, result)
            self.assertEqual(json.loads(self.svc.store.backup()['audit'][-1]['data'])['via'], 'iPhone · ' + CLIENT_NAME)
            body.update(revision=body['revision'] + 1, note='同时带 Cookie 的手机更新')
            self.assertEqual(self.http('/api/records', body, auth=bearer, owner=True, connection=connection)[0], 200)
            self.assertEqual(json.loads(self.svc.store.backup()['audit'][-1]['data'])['via'], 'iPhone · ' + CLIENT_NAME)
            body.update(revision=body['revision'] + 1, note='示例浏览器更新')
            self.assertEqual(self.http('/api/records', body, owner=True, connection=connection)[0], 200)
        self.assertNotIn('via', json.loads(self.svc.store.backup()['audit'][-1]['data']))

    def test_expiry_offline_refresh_activity_and_revoke(self):
        tokens = self.tokens()
        self.now += 14 * 86400
        self.assert_invalid(self.http('/api/state', auth=self.bearer(tokens)))
        refresh = tokens['refresh_token']
        self.assertEqual(self.refresh(refresh, resource=None)[:2], (400, {'error': 'invalid_target'}))
        self.assertEqual(self.refresh(refresh, resource=self.mcp_resource)[1]['error'], 'invalid_grant')
        self.assertEqual(self.refresh(refresh, scope=INVENTORY)[1]['error'], 'invalid_scope')
        status, renewed, _ = self.refresh(refresh, scope=APP_SCOPE)
        self.assertEqual(status, 200, renewed)
        self.assertNotEqual(renewed['refresh_token'], refresh)
        self.now += 7
        self.assertEqual(self.http('/api/state', auth=self.bearer(renewed))[0], 200)
        mcp_code = self.approval(INVENTORY, resource=self.mcp_resource)['code'][0]
        status, mcp, _ = self.exchange(mcp_code, resource=self.mcp_resource)
        self.assertEqual(status, 200, mcp)
        grants = self.http('/api/oauth/grants', owner=True)[1]['grants']
        grant = next(g for g in grants if g['resource'] == self.resource)
        self.assertEqual((grant['name'], grant['scopes'], grant['lastUsed']), (CLIENT_NAME, [APP_SCOPE], self.now))
        status, result, _ = self.http('/api/oauth/grants/revoke', {'id': grant['id']}, owner=True, origin=self.origin)
        self.assertEqual((status, [g['resource'] for g in result['grants']]), (200, [self.mcp_resource]))
        self.assertEqual(self.mcp(mcp['access_token'])[0], 200)
        self.assert_invalid(self.http('/api/state', auth=self.bearer(renewed)))
        self.assertEqual(self.refresh(renewed['refresh_token'])[1]['error'], 'invalid_grant')

    def test_replay_and_client_revocation(self):
        tokens = self.tokens()
        first_refresh = tokens['refresh_token']
        rotated = self.refresh(first_refresh)[1]
        self.assertEqual(self.refresh(first_refresh)[1]['error'], 'invalid_grant')
        self.assert_invalid(self.http('/api/state', auth=self.bearer(rotated)))
        for kind, fields in (('refresh_token', {}), ('access_token', {}), ('access_token', {'resource': self.mcp_resource})):
            with self.subTest(kind=kind, fields=fields):
                tokens = self.tokens()
                payload = {'client_id': self.client, 'token': tokens[kind], **fields}
                self.assertEqual(self.http('/oauth/revoke', payload, form=True)[0], 200)
                self.assert_invalid(self.http('/api/state', auth=self.bearer(tokens)))
                self.assertEqual(self.refresh(tokens['refresh_token'])[1]['error'], 'invalid_grant')

    def test_no_public_origin(self):
        tokens = self.tokens()
        self.svc.public_origin = None
        self.origin = f'http://127.0.0.1:{self.port}'
        self.client = self.register()
        self.assertEqual(self.http(APP_METADATA)[0], 404)
        self.assertEqual(self.http('/.well-known/oauth-protected-resource/mcp')[0], 200)
        self.assertEqual(self.http('/api/state', auth=self.bearer(tokens), owner=True)[0], 401)
        headers = self.start(APP_SCOPE, resource=self.origin + '/api')[2]
        self.assertEqual(parse_qs(urlsplit(headers['Location']).query)['error'], ['invalid_target'])
        self.svc.auth = None  # 无登录的本机 HTTP 服务也不会接受 Bearer。
        self.assertEqual(self.http('/api/state')[0], 200)
        self.assertEqual(self.http('/api/state', auth=self.bearer(tokens))[0], 401)
