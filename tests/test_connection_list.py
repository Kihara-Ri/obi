"""「已连接」列表：最近活动跨重启保存、同一客户端分组、闲置判断与批量撤销。"""
import unittest

from oauth_fixture import OAuthFixture
from server.mcp import mcp_activity
from server.activity import Journal
from server.auth.connection_list import IDLE_DAYS, annotate, callback
from server.auth.oauth_store import OAuthStore

DAY = 86400


class ConnectionListTests(OAuthFixture, unittest.TestCase):
    def connect(self, **kwargs):
        return self.exchange(self.approval(**kwargs)['code'][0])[1]['access_token']

    def listing(self):
        return self.http('/api/clients', owner=True)[1]

    def revoke(self, keys, **kwargs):
        return self.http('/api/clients/revoke', {'connections': keys}, owner=True, **{'origin': self.origin, **kwargs})

    def restart(self):
        mcp_activity._SEEN.clear()
        self.svc.oauth = OAuthStore(self.svc.auth, clock=lambda: self.now)

    def test_last_use_survives_restart_and_access_token_cleanup(self):
        self.assertEqual(self.mcp(self.connect())[0], 200)
        used = self.listing()['grants'][0]['lastUsed']
        self.now += 2 * DAY
        with self.svc.oauth.database(write=True) as db:
            db.execute('DELETE FROM oauth_access')
        self.restart()
        self.assertAlmostEqual(self.listing()['grants'][0]['lastUsed'], used, delta=5)

    def test_saving_is_rate_limited_and_never_goes_back(self):
        store, at = self.svc.oauth, [1000]
        def saved():
            with store.database() as db:
                return db.execute("SELECT at FROM connection_use WHERE key='client:a'").fetchone()['at']
        for now, expected in ((1000, 1000), (1200, 1000), (1300, 1300)):
            at[0] = now
            mcp_activity.seen('client:a', clock=lambda: at[0], store=store)
            self.assertEqual(saved(), expected)
        self.assertEqual(mcp_activity.last('client:a', store), 1300)
        mcp_activity._save(store, {'client:a': 5})
        self.assertEqual(saved(), 1300)

    def test_first_start_reads_the_activity_journal_once(self):
        journal = Journal(self.root)
        journal.append(dict(connection='client:旧令牌'))
        self.svc.oauth.used.clear()
        mcp_activity.backfill(self.svc.oauth, journal)
        self.restart()
        self.assertTrue(mcp_activity.last('client:旧令牌', self.svc.oauth))

    def test_reauthorized_client_is_grouped_and_old_one_is_superseded(self):
        old = self.connect()
        self.now += DAY
        self.client = self.register()          # 重新注册会得到新编号，仍是同一客户端
        self.connect()
        newer, older = self.listing()['grants']
        self.assertEqual(newer['group'], older['group'])
        self.assertEqual((newer['idle'], older['idle'], newer['mark']), ('', 'superseded', '>_'))
        mcp_activity.seen('grant:' + older['id'], clock=lambda: self.now + 1, store=self.svc.oauth)
        self.assertEqual([g['idle'] for g in self.listing()['grants']], ['', ''])   # 旧设备还在用
        self.assertNotEqual(old, newer['id'])

    def test_rules(self):
        now = 100 * DAY
        def grant(**kwargs):
            return {'name': 'A', 'resource': 'https://o.test/mcp', 'redirectUri': 'https://chatgpt.com/cb',
                    'createdAt': now, 'expiresAt': None, 'lastUsed': None, **kwargs}
        stale = now - IDLE_DAYS * DAY
        rows = [grant(), grant(createdAt=stale, name='B'), grant(createdAt=stale + 1, name='C'),
                grant(createdAt=stale, name='D', lastUsed=now), grant(createdAt=now - 9, name='E'),
                grant(expiresAt=now + 900, name='E'), grant(createdAt=now - 9, redirectUri='https://evil.test/cb')]
        clients = [{'createdAt': '1970-01-02T00:00:00Z', 'lastUsed': 5}, {'createdAt': None, 'lastUsed': now}]
        annotate(rows, clients, now)
        self.assertEqual([r['idle'] for r in rows], ['', 'unused', '', '', '', '', ''])
        self.assertEqual((rows[0]['mark'], rows[-1]['mark']), ('GPT', ''))   # 自报同名但回调不同，不并组
        self.assertEqual([(c['idle'], c['lastUsed']) for c in clients], [('unused', None), ('', now)])
        self.assertEqual([callback(u) for u in ('http://localhost:9/x', 'com.sample.obi:/oauth')], ['本机', 'com.sample.obi'])

    def test_bulk_revoke(self):
        tokens = [self.connect(), self.connect()]
        keep = self.connect()
        token = self.http('/api/clients/issue', {'name': '甲', 'scopes': ['insight:read']}, owner=True)[1]['token']
        ids = {self.svc.oauth.access(t, self.resource)['id'] for t in tokens}
        keys = ['grant:' + i for i in ids] + ['client:甲']
        for bad in ([], 'grant:x', ['other:x'], ['grant:'], [1], ['grant:x'] * 101):
            self.assertEqual(self.revoke(bad)[0], 400, bad)
        self.assertEqual(self.revoke(keys, origin=None)[0], 400)
        self.assertEqual(self.http('/api/clients/revoke', {'connections': keys}, origin=self.origin)[0], 401)
        self.assertEqual(len(self.listing()['grants']), 3)
        for _ in range(2):                      # 重试同一批不报错
            status, data, _ = self.revoke(keys)
            self.assertEqual((status, len(data['grants']), data['clients']), (200, 1, []))
        self.assertEqual([self.mcp(t)[0] for t in (*tokens, token, keep)], [401, 401, 401, 200])


if __name__ == '__main__':
    unittest.main()
