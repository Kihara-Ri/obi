"""Concurrent MCP previews and commits against an isolated sample ledger."""
from concurrent.futures import ThreadPoolExecutor
from copy import copy
from threading import Barrier, Event
from unittest.mock import patch

from mcp_fixture import McpCase
from server.mcp import mcp_editions
from server.auth.oauth_device import LIBRARY


class CopyConcurrency(McpCase):
    def setUp(self):
        super().setUp()
        self.enable_reviews()
        self.complete(*(self.ids[k] for k in ('lift-fists', 'red', 'dsotm-jp', 'wywh')))
        self.t = self.token('library', *LIBRARY.split())

    def ok(self, name, **args):
        result, data = self.call(self.t, name, args)
        self.assertFalse(result['isError'], data)
        if data.get('approvalRequired'):
            self.approve(data['plan'])
        return data

    def record(self, key):
        return self.ok('get_listing_package', id=self.ids[key], photos=False)

    def request(self, key, edition=False):
        revision = self.record(key)['revision']
        args = dict(id=self.ids[key], revision=revision)
        if edition:
            args['changes'] = dict(condition='测试', evidence={'condition':'测试照片'})
            return 'update_edition', dict(input=args)
        return 'save_listing_copy', dict(input=dict(args, title=key, body='测试文案'))

    def concurrent(self, requests):
        barrier = Barrier(len(requests))
        def run(request):
            client = copy(self)  # Each HTTP client owns its JSON-RPC sequence.
            barrier.wait(timeout=5)
            return client.call(self.t, *request)[1]
        with ThreadPoolExecutor(len(requests)) as pool:
            return list(pool.map(run, requests))

    def test_independent_copies(self):
        keys = ['lift-fists', 'red', 'dsotm-jp', 'wywh']
        requests = [self.request(key, idx % 2) for idx, key in enumerate(keys)]
        previews = self.concurrent(requests)
        for preview in previews:
            self.approve(preview['plan'])
        commits = [(name, dict(plan=p['plan'])) for (name, _), p in zip(requests, previews)]
        for receipt in self.concurrent(commits):
            self.assertTrue(receipt['committed'])
        for idx, key in enumerate(keys):
            row = self.record(key)
            self.assertEqual(row['revision'], requests[idx][1]['input']['revision'] + 1)
            if idx % 2:
                self.assertEqual(row['facts']['copy']['condition'], '测试')
            else:
                self.assertEqual(row['salesCopy']['title'], key)

    def test_same_copy_and_replay(self):
        key = 'lift-fists'
        before = self.record(key)['revision']
        requests = [self.request(key, edition) for edition in (False, True)]
        commits = [(name, dict(plan=self.ok(name, **args)['plan'])) for name, args in requests]
        results = self.concurrent(commits * 2)
        self.assertEqual(results[:2], results[2:])
        self.assertEqual(sum(bool(r.get('committed')) for r in results), 2)
        self.assertEqual(sum(r.get('code') == 'conflict' for r in results), 2)
        self.assertEqual(self.record(key)['revision'], before + 1)

    def test_unrelated_commit_during_preview(self):
        name, args = self.request('red', True)
        other, request = self.request('lift-fists')
        plan = self.ok(other, **request)['plan']
        entered, resume = Event(), Event()
        original = mcp_editions.prepare

        def paused(*args):
            result = original(*args)
            entered.set()
            self.assertTrue(resume.wait(4))
            return result

        with patch.object(mcp_editions, 'prepare', paused), ThreadPoolExecutor(1) as pool:
            future = pool.submit(copy(self).ok, name, **args)
            try:
                self.assertTrue(entered.wait(3))
                self.assertTrue(self.ok(other, plan=plan)['committed'])
            finally:
                resume.set()
            self.assertTrue(self.ok(name, plan=future.result()['plan'])['committed'])

    def test_financial_plan_still_checks_ledger(self):
        plan = self.ok('manage_sale', input=dict(action='sell', ids=[self.ids['red']],
                       gross='50', channel='店面', currency='CNY', date='2026-12-01'))['plan']
        name, args = self.request('lift-fists')
        self.ok(name, plan=self.ok(name, **args)['plan'])
        self.assertEqual(self.call(self.t, 'manage_sale', dict(plan=plan))[1]['code'], 'conflict')
