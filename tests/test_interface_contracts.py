"""HTTP、MCP、使用文档与介绍站的接口一致性检查。"""
import ast
from pathlib import Path
import re
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from domain import ValidationError
from server import http_endpoints as endpoints, mcp_tools, routes
from server.agent_auth import SCOPES
from server.operation_refs import References
from tools.seed_samples import open_store, seed

ROOT = Path(__file__).resolve().parents[1]


class InterfaceContracts(unittest.TestCase):
    def test_routes_and_docs(self):
        docs = (ROOT / 'docs/HTTP接口一览.md').read_text()
        site = ''.join(path.read_text() for path in (ROOT / 'site/src/lib').glob('api-*.ts'))
        site = site.replace('p: bulk,', "p: '/api/bulk',")
        rows = re.findall(r"m: '(GET|POST)', p: '([^']+)'", site)
        self.assertFalse(routes.GET.keys() & routes.TOKEN_GET.keys())
        self.assertFalse(routes.POST.keys() & routes.UPLOAD.keys())
        self.assertLessEqual(routes.PUBLIC_GET, routes.GET.keys())
        for node in ast.parse(Path(endpoints.__file__).read_text()).body:
            if isinstance(node, ast.Assign) and isinstance(node.value, ast.Dict):
                keys = [ast.unparse(k) for k in node.value.keys]
                self.assertEqual(len(keys), len(set(keys)), node.lineno)
        for method, paths in [('GET', [*routes.GET, *routes.GET_PREFIX, *routes.TOKEN_GET]),
                              ('POST', [*routes.POST, *routes.UPLOAD])]:
            for path in paths:
                with self.subTest(method=method, path=path):
                    self.assertTrue(any(method in line.split('|')[1] and '`' + path in line
                                        for line in docs.splitlines() if line.startswith('| ')))
                    self.assertTrue(any(m == method and (p.startswith(path) if path.endswith('/') else p == path)
                                        for m, p in rows))
                    if method == 'GET':
                        fn, auth = routes.resolve_get(path)
                    elif path in routes.POST:
                        fn, auth, locked = routes.resolve_post(path)
                        self.assertIsInstance(locked, bool)
                    else:
                        fn, limit = routes.UPLOAD[path]
                        self.assertGreater(limit, 0)
                        auth = True
                    self.assertTrue(callable(fn))
                    self.assertTrue(callable(auth) or type(auth) is bool)

    def test_tools_and_access(self):
        docs = (ROOT / 'docs/MCP接入.md').read_text()
        site = ''.join(path.read_text() for path in (ROOT / 'site/src/lib').glob('api-*.ts'))
        rows = re.findall(r"name: '([^']+)', title: '[^']*', scope: '([^']*)'", site)
        self.assertCountEqual([name for name, _ in rows], mcp_tools.BY_NAME.keys())
        self.assertEqual(mcp_tools.visible([]), [])
        self.assertEqual(mcp_tools.visible(SCOPES), mcp_tools.TOOLS)
        for name, description in rows:
            with self.subTest(name=name):
                self.assertIn(name, docs)
                tool = mcp_tools.BY_NAME[name]
                requirement = tool['scope']
                if not requirement:
                    self.assertIn(name, ('show_choices', 'get_operation_receipts'))
                    continue
                scopes = {requirement} if isinstance(requirement, str) else set(requirement)
                self.assertLessEqual(scopes, set(SCOPES))
                self.assertEqual(scopes, set(description.replace('/', ' ').split()))
                self.assertEqual('/' in description, isinstance(requirement, list))
                for scope in scopes:
                    allowed = scopes - {scope}
                    expected = isinstance(requirement, list) and bool(allowed)
                    self.assertEqual(tool in mcp_tools.visible(allowed), expected)
                    self.assertEqual(mcp_tools.missing(tool, allowed) is None, expected)

    def test_copy_pages_never_reopen_the_ledger_for_identity(self):
        with TemporaryDirectory() as directory:
            seed(Path(directory))
            store = open_store(Path(directory))
            svc = SimpleNamespace(store=store)
            for name in ('list_domestic_inventory', 'find_copies', 'find_listing_copies', 'find_purchases'):
                args = {} if name == 'list_domestic_inventory' else {'q': 'Pink Floyd'}
                with self.subTest(name=name), patch.object(store, 'connect', wraps=store.connect) as connect:
                    caller = SimpleNamespace(mcp_caller=('test', {'inventory:read'}))
                    copies = mcp_tools.BY_NAME[name]['run'](caller, svc, args)['copies']
                    self.assertTrue(copies)
                    self.assertEqual(connect.call_count, 1)
                    for item in copies:
                        self.assertLessEqual({'revision', 'location', 'status', 'barcode'}, item.keys())
                        self.assertFalse({'actual', 'price', 'cost', 'notes'} & item.keys())

    def test_plan_rechecks_owner_and_replays_only_success(self):
        refs = References()
        ref = refs.issue('owner', 'test', 42)
        with self.assertRaises(ValidationError):
            refs.commit('other', 'test', ref, self.fail)
        with self.assertRaises(ValueError):
            refs.commit('owner', 'test', ref, lambda _: int('bad'))
        self.assertEqual(refs.commit('owner', 'test', ref, str), '42')
        replayed = []
        self.assertEqual(refs.commit('owner', 'test', ref, self.fail, replayed.append), '42')
        self.assertEqual(replayed, ['42'])
