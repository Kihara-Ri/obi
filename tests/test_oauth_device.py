"""Cross-device approval, one-time redemption, refresh, revocation and real wanted tools."""
import io
import json
import unittest
from concurrent.futures import ThreadPoolExecutor
from contextlib import redirect_stdout
from unittest.mock import patch

from device_fixture import DeviceFixture
from tools import obi_codex
from tools.seed_samples import RECORDS


class DeviceTests(DeviceFixture, unittest.TestCase):
    def test_binding(self):
        reply = self.start()
        body = dict(request=self.handle)
        self.assertEqual(self.http('/api/oauth/device', body, origin=self.origin)[0], 401)
        detail = self.phone()[1]
        self.assertEqual(detail['userCode'], reply['user_code'])
        self.assertEqual([s['id'] for s in detail['scopes']], self.mac.scope.split())
        self.assertNotIn(reply['device_code'], json.dumps(detail))
        body.update(csrf=detail['csrf'], decision='once')
        self.assertEqual(self.http('/api/oauth/device', body, cookie=self.cookie)[0], 403)
        self.assertEqual(self.phone(decision='once', csrf='bad')[0], 403)
        self.assertEqual(self.phone(decision='other', csrf=detail['csrf'])[0], 400)
        self.assertEqual(self.poll(device_code=self.handle)['error'], 'invalid_grant')
        self.assertEqual(self.poll(resource=self.origin + '/api')['error'], 'invalid_grant')
        self.assertEqual(self.poll(client_id='other')['error'], 'invalid_grant')
        self.decide('once')
        self.assertEqual(self.phone(decision='once', csrf=detail['csrf'])[0], 400)
        self.now += 5
        with ThreadPoolExecutor(2) as pool:
            results = list(pool.map(lambda _: self.poll(), range(2)))
        self.assertEqual(sum('access_token' in r for r in results), 1)
        self.assertTrue(all('refresh_token' not in r for r in results))
        token = next(r['access_token'] for r in results if 'access_token' in r)
        self.assertEqual(self.http('/mcp', dict(jsonrpc='2.0', id=1, method='tools/list'), bearer=token)[0], 200)
        self.now += 895
        self.assertEqual(self.http('/mcp', {}, bearer=token)[0], 401)

    def test_deny_expiry_and_backoff(self):
        self.start()
        self.assertEqual(self.poll()['error'], 'slow_down')
        self.now += 10
        self.assertEqual(self.poll()['error'], 'authorization_pending')
        self.decide('deny')
        self.now += 10
        self.assertEqual(self.poll()['error'], 'access_denied')
        self.assertEqual(self.poll()['error'], 'invalid_grant')
        self.start()
        self.now += 600
        self.assertEqual(self.phone()[0], 400)
        self.assertEqual(self.poll()['error'], 'expired_token')
        self.start()
        self.decide('remember')
        self.now += 600
        self.assertEqual(self.poll()['error'], 'expired_token')
        self.assertEqual(self.http('/api/oauth/grants', cookie=self.cookie)[1]['grants'], [])

    def test_refresh_replay_and_scope(self):
        self.start()
        self.decide('remember')
        self.now += 5
        result = self.poll()
        self.assertEqual(result['scope'], self.mac.scope)
        payload = dict(jsonrpc='2.0', id=1, method='tools/call', params={'name': 'find_purchases'})
        self.assertEqual(self.http('/mcp', payload, bearer=result['access_token'])[0], 403)
        args = dict(self.params, refresh_token=result['refresh_token'], grant_type='refresh_token')
        self.assertEqual(self.http('/oauth/token', dict(args, scope='inventory:read'), form=True)[0], 400)
        new = self.http('/oauth/token', args, form=True)[1]
        self.assertEqual(self.http('/oauth/token', args, form=True)[1]['error'], 'invalid_grant')
        self.assertEqual(self.http('/mcp', payload, bearer=new['access_token'])[0], 401)

    def test_start_limit_and_target(self):
        for extra in [dict(scope='app:ledger'), dict(resource=self.origin + '/api'), dict(client_id='bad')]:
            params = dict(self.params, scope=self.mac.scope)
            self.assertEqual(self.http('/oauth/device/start', {**params, **extra}, form=True)[0], 400)
        for _ in range(10):
            self.start()
        self.assertEqual(self.http('/oauth/device/start', params, form=True)[0], 429)
        self.now += 60
        self.start()

    def test_revoke_before_collection(self):
        self.start()
        self.decide('remember')
        grant = self.http('/api/oauth/grants', cookie=self.cookie)[1]['grants'][0]
        self.assertEqual(self.http('/api/oauth/grants/revoke', {'id': grant['id']},
                                   origin=self.origin, cookie=self.cookie)[0], 200)
        self.now += 5
        self.assertEqual(self.poll()['error'], 'invalid_grant')

    def test_mac_adapter(self):
        def call(name, **args):
            req = dict(id=1, method='tools/call', params=dict(name=name, arguments=args))
            return obi_codex.dispatch(self.mac, req)['result']['structuredContent']

        def sleep(seconds):
            self.now += seconds
            self.handle = out.getvalue().split('#device=')[1].splitlines()[0]
            detail = self.decide('remember')
            self.assertIn(detail['userCode'], out.getvalue())

        with patch('http.client.HTTPSConnection', self.connection), \
                patch('time.sleep', sleep), patch('time.time', lambda: self.now), redirect_stdout(io.StringIO()) as out:
            self.mac.login()
            self.assertNotIn('device_code', out.getvalue())
            self.assertNotIn(self.mac.access(), out.getvalue())
            self.assertEqual(self.mac.file.stat().st_mode & 0o777, 0o600)
            record = RECORDS[0][1]
            album = {k: record[k] for k in ('artist', 'title')}
            before = call('list_wanted', q=album['title'])
            self.assertFalse(before['items'])
            self.sample_catalog()
            self.assertEqual(call('add_wanted', items=[album], revision=0)['code'], 'invalid_argument')
            choice = call('resolve_albums', items=[album])['results'][0]
            self.assertEqual(choice['status'], 'matched')
            args = dict(candidates=[choice['candidate']], target={'kind': 'mine'}, revision=before['revision'])
            args = dict(plan=call('prepare_wanted', **args)['plan'])
            created = call('add_wanted', **args)['added'][0]
            self.assertEqual(created['source'], 'musicbrainz')
            self.assertEqual(call('add_wanted', **args)['added'][0]['id'], created['id'])
            old = self.mac.load()['refresh_token']
            self.now += 901
            self.assertEqual(call('list_wanted', q=album['title'])['items'], [created])
            self.assertNotEqual(old, self.mac.load()['refresh_token'])
            token = self.mac.access()
            self.mac.logout()
            self.assertFalse(self.mac.file.exists())
            self.assertEqual(self.http('/mcp', {}, bearer=token)[0], 401)
