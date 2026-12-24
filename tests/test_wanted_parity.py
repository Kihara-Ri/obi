"""Exercise real authenticated HTTP handlers over isolated memory streams."""
import json
import unittest
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
from unittest.mock import patch

from device_fixture import DeviceFixture
from domain import ValidationError
from server.auth import agent_clients
from server.reservations import wanted
from server.reservations.wanted_edits import BASE
from tools.seed_samples import wanted_group, RECORDS

ALBUM = {k: RECORDS[0][1][k] for k in ('artist', 'title')}
ALL = ['catalog:read', 'reserve:read', 'reserve:add', 'reserve:edit', 'reserve:repair', 'reserve:write']


class WantedFixture(DeviceFixture, unittest.TestCase):
    def setUp(self):
        super().setUp()
        self.sample_catalog()
        self.token = agent_clients.issue(self.root, '样本', ALL)

    def call(self, name, fail=None, token=None, **args):
        body = dict(id=1, jsonrpc='2.0', method='tools/call', params=dict(name=name, arguments=args))
        status, result, _ = self.http('/mcp', body, bearer=token or self.token)
        self.assertEqual(status, 200, result)
        result = result['result']
        data = result['structuredContent']
        self.assertEqual(result['isError'], bool(fail), data)
        if fail: self.assertEqual(data['code'], fail)
        return data

    def web(self, path, **args):
        status, data, _ = self.http('/api/' + path, args, cookie=self.cookie, origin=self.origin)
        self.assertEqual(status, 200, data)
        return data

    def candidate(self):
        return self.call('resolve_albums', items=[ALBUM])['results'][0]['candidate']

    def plan(self, revision=0, **target):
        ref = self.candidate()
        return self.call('prepare_wanted', revision=revision, candidates=[ref, ref], target=target or {'kind': 'mine'})['plan']

    def doc(self):
        return wanted.load(self.svc.store)


class Parity(WantedFixture):
    def test_picker_differential(self):
        hit, = self.web('catalog/search', text=ALBUM['title'])['albums']
        picked = {k: hit[k] for k in ('artist', 'title', 'cover', 'year', 'source')}
        picked.update(albumId=hit['id'])
        ids = ['1' * 32, '2' * 32, '3' * 32]
        web = Parity()
        web.setUp()
        self.addCleanup(web.doCleanups)
        with patch('storage.uid', side_effect=ids), patch('storage.now', return_value='2026-01-01'):
            web.web('reservations', action='new_order', customer={'name': '样本客户'}, order={},
                    items=[picked], expectedRevision=0)
        plan = self.plan(kind='new_customer', name='样本客户')
        with patch('storage.uid', side_effect=ids), patch('storage.now', return_value='2026-01-01'):
            receipt = self.call('add_wanted', plan=plan)
        actual = self.doc()
        item, = actual['people'][0]['orders'][0]['items']
        self.assertEqual(item.pop('via'), 'MCP · 样本')
        self.assertEqual(actual, web.doc())
        self.assertEqual(receipt['added'], self.call('list_wanted')['items'])
        self.assertEqual(self.call('withdraw_wanted', plan=receipt['undo'])['withdrawn'], [ids[-1]])
        self.assertFalse(self.doc()['people'])

    def test_scope_replay_stale_and_injection(self):
        other = agent_clients.issue(self.root, '另一个', ALL)
        old = agent_clients.issue(self.root, '旧连接', ['reserve:read', 'reserve:write'])
        plan = self.plan()
        self.call('add_wanted', 'insufficient_scope', token=old, plan=plan)
        self.call('add_wanted', 'invalid_argument', token=other, plan=plan)
        self.call('add_wanted', 'invalid_argument', items=[ALBUM], target={'kind': 'mine'}, revision=0)
        for key in ('JAN', 'requirement', 'note', 'deposit', 'explicit', 'albumId', 'cover', 'revision', 'target'):
            self.call('add_wanted', 'invalid_argument', plan=plan, **{key: True})
            self.call('resolve_albums', 'invalid_argument', items=[dict(ALBUM, **{key: True})])
        self.call('choose_wanted_target', 'invalid_argument', candidate=self.candidate(), note='x')
        self.call('prepare_wanted', 'invalid_argument', candidates=['invented'], target={'kind': 'mine'}, revision=0)
        stale = self.plan()
        with ThreadPoolExecutor(2) as pool:
            a, b = pool.map(lambda _: self.call('add_wanted', plan=plan), range(2))
        self.assertEqual(a, b)
        self.call('add_wanted', 'stale_revision', plan=stale)
        again = self.call('add_wanted', plan=self.plan(1))
        self.assertEqual(again['existing'], a['added'])
        self.assertEqual(self.doc()['revision'], 1)
        with patch('time.time', return_value=10**11):
            self.call('add_wanted', 'invalid_argument', plan=plan)

    def test_unavailable_none_ambiguous_and_batch(self):
        mb = self.svc.releases._mb_json
        mb.side_effect = ValidationError('offline')
        self.assertEqual(self.call('resolve_albums', items=[ALBUM])['results'][0]['status'], 'unavailable')
        mb.side_effect = None
        mb.return_value = {'release-groups': []}
        self.assertEqual(self.call('resolve_albums', items=[ALBUM])['results'][0]['status'], 'not_found')
        mb.return_value = {'release-groups': [wanted_group(), dict(wanted_group(), id=wanted_group(1)['id'])]}
        hits = self.call('resolve_albums', items=[dict(ALBUM, title='another')])['results'][0]
        self.assertEqual((hits['status'], len(hits['candidates'])), ('ambiguous', 2))
        card = self.call('show_choices', **hits['choiceRequest'])
        self.assertEqual(len(card['options']), 2)  # One displayed work plus continue searching.
        self.assertEqual(card['options'][0]['label'], ALBUM['title'])
        self.assertEqual(card['options'][1]['action'], 'keep_searching')
        self.assertFalse(card['multiple'])
        self.assertEqual(self.doc()['revision'], 0)
        with patch('server.reservations.wanted_catalog.works', return_value=([dict(ALBUM, id=wanted_group()['id'],
                                                                     source='musicbrainz')], False)) as pages:
            results = self.call('resolve_albums', items=[ALBUM, ALBUM])['results']
            pages.assert_called_once()
            self.assertEqual(results[0]['candidate'], results[1]['candidate'])
            self.assertIn('/front-250', results[0]['candidates'][0]['cover'])
        self.assertEqual(self.doc()['revision'], 0)

    def test_phone_confirm(self):
        row = self.call('add_wanted', plan=self.plan())['added'][0]
        expected = {k: dict(row, personId='me')[k] for k in BASE}
        args = dict(revision=1, expected=expected, changes={'requirement': '指定要求'})
        self.call('edit_wanted', 'invalid_argument', explicit=True, **args)
        url = self.call('edit_wanted', **args)['confirmationUrl']
        def phone(**extra):
            return self.http('/api/oauth/wanted-edit', dict(request=url.split('=')[1], **extra),
                             origin=self.origin, cookie=self.cookie)
        detail = phone()[1]
        self.assertEqual(detail['diff']['after'], args['changes'])
        self.assertEqual(phone(decision='once', csrf='x')[0], 403)
        self.assertEqual(self.doc()['mine'][0]['requirement'], '')
        self.assertEqual(phone(decision='once', csrf=detail['csrf'])[0], 200)
        self.assertEqual(phone(decision='once', csrf=detail['csrf'])[0], 400)
        self.assertEqual(self.doc()['mine'][0]['requirement'], '指定要求')

    def test_repair_protection(self):
        raw = dict(ALBUM, via='MCP · 旧样本', requirement='误填', note='保留', deposit='7.50')
        self.svc.store.change_reservations(dict(action='new_order', customer={'name': '样本'}, order={},
                                                items=[raw, ALBUM], expectedRevision=0))
        before = self.doc()
        person = before['people'][0]
        order = person['orders'][0]
        item = order['items'][0]
        old = {k: dict(item, personId=person['id'], orderId=order['id'])[k] for k in BASE}
        tool = 'repair_wanted_metadata'
        for k in ('note', 'orderId', 'personId'):
            self.call(tool, 'stale_revision', revision=1, items=[dict(expected=dict(old, **{k: 'x'}), clear=['note'])])
        change = dict(expected=old, clear=['requirement'])
        preview = self.call(tool, revision=1, items=[change])
        self.assertEqual(self.doc(), before)
        self.call(tool, plan=preview['plan'])
        item['requirement'] = ''
        before['revision'] = 2
        self.assertEqual(self.doc(), before)
        change.update(expected=dict(old, requirement=''), candidate=self.candidate())
        preview = self.call(tool, revision=2, items=[change])
        self.call(tool, plan=preview['plan'])
        item.update(preview['changes'][0]['after'])
        before['revision'] = 3
        self.assertEqual(self.doc(), before)
        self.assertEqual(item['albumId'], wanted_group()['id'])
        plan = self.call(tool, revision=3, items=[dict(change, clear=['note'])])['plan']
        self.web('reservations', action='save_item', expectedRevision=3, personId=person['id'], orderId=order['id'],
                 item=dict(item, note='人工修改'))
        self.call(tool, 'stale_revision', plan=plan)
        with closing(self.svc.store.connect()) as db:
            audit = db.execute("SELECT data FROM audit WHERE action='修复委托资料'").fetchall()
        self.assertEqual(json.loads(audit[0][0])['request']['changes'][0]['before'], {'requirement': '误填'})
        self.assertEqual(self.doc()['people'][0]['orders'][0]['items'][0]['note'], '人工修改')
        self.call(tool, 'invalid_argument', revision=4,
                  items=[dict(expected=dict(old, requirement='', note='人工修改'), clear=['note'])])

    def test_repair_preview_cli_and_reapproval(self):
        from tools.repair_wanted import run
        from tools import obi_codex
        self.mac.repair = True
        self.mac.scope = 'reserve:read catalog:read reserve:repair'
        self.start()
        self.assertEqual([s['id'] for s in self.phone()[1]['scopes']], self.mac.scope.split())
        self.decide('once')
        self.now += 5
        token = self.poll()['access_token']
        with patch('http.client.HTTPSConnection', self.connection), patch.object(self.mac, 'access', return_value=token):
            def call(name, **args):
                result = obi_codex.dispatch(self.mac, dict(id=1, method='tools/call', params=dict(name=name, arguments=args)))
                self.assertFalse(result['result']['isError'], result)
                return result['result']['structuredContent']
            self.svc.store.change_reservations(dict(action='add_items', expectedRevision=0, personId='me', orderId='me',
                                                     items=[dict(ALBUM, via='MCP · 样本', note='误填') for _ in range(8)]))
            items = [dict(expected={k: dict(i, personId='me', orderId='me')[k] for k in BASE},
                          clear=['note']) for i in self.doc()['mine']]
            manifest = dict(revision=1, items=items)
            self.assertTrue(run(call, manifest)['dryRun'])
            self.assertEqual(self.doc()['revision'], 1)
            self.assertEqual(len(run(call, manifest, lambda _: True)['changes']), 8)
            self.assertEqual(self.doc()['revision'], 2)
            self.assertEqual([i['note'] for i in self.doc()['mine']], [''] * 8)
