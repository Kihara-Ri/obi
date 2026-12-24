"""运行时模块之间的静态依赖与账本读写边界，含函数内的延迟导入。"""
import ast
from graphlib import TopologicalSorter
from importlib.util import resolve_name
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
LEDGER_SQL = re.compile(
    r'\b(?:insert(?:\s+or\s+\w+)?\s+into|replace\s+into|update|from|join)\s+'
    r'(?:main\.)?[`"\[]?(?:meta|records|sales|shipments|audit|op_receipts)\b', re.I)


# These own separate databases. Even here, ledger table SQL is forbidden.
INDEPENDENT_DATABASES = {
    'auth/oauth_device.py', 'auth/oauth_grants.py', 'auth/oauth_store.py', 'auth/oauth_tokens.py',
    'cover_store.py', 'mcp/mcp_activity.py', 'sync/sync_feed.py',
}


def imports(tree, package, modules):
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            yield from (item.name for item in node.names)
        elif isinstance(node, ast.ImportFrom):
            base = resolve_name('.' * node.level + (node.module or ''), package)
            for alias in node.names:
                child = base + '.' + alias.name
                yield child if child in modules else base


class ArchitectureTests(unittest.TestCase):
    def test_runtime_dependencies(self):
        paths = [*ROOT.glob('*.py'), *(ROOT / 'server').rglob('*.py'), *(ROOT / 'obi_core').rglob('*.py')]
        modules = {'.'.join(p.relative_to(ROOT).with_suffix('').parts).removesuffix('.__init__'): p for p in paths}
        self.assertEqual(len(modules), len(paths), '包和文件不应使用相同的模块名')
        graph = {}
        for name, path in modules.items():
            package = name if path.name == '__init__.py' else name.rpartition('.')[0]
            source = path.read_text()
            deps = set(imports(ast.parse(source), package, modules))
            if name != 'app' and not name.startswith('server'):
                self.assertFalse({'server', 'app'} & {d.split('.')[0] for d in deps}, name)
            if name.startswith('server.'):
                self.assertNotIn('app', deps, name)
            if name != 'storage':
                self.assertLessEqual(len(source.splitlines()), 200, name)
            graph[name] = deps & modules.keys()
        list(TopologicalSorter(graph).static_order())

    def test_ledger_access(self):
        for path in (ROOT / 'server').rglob('*.py'):
            module = path.relative_to(ROOT / 'server').as_posix()
            for node in ast.walk(ast.parse(path.read_text())):
                if isinstance(node, ast.Attribute) and node.attr in {'execute', 'executemany', 'executescript'}:
                    self.assertIn(module, INDEPENDENT_DATABASES, f'{module}:{node.lineno}')
                if isinstance(node, ast.Constant) and isinstance(node.value, str):
                    self.assertNotRegex(node.value, LEDGER_SQL, f'{path.name}:{node.lineno}')
                if isinstance(node, ast.Attribute) and node.attr == 'connect':
                    owner = ast.unparse(node.value).split('.')[-1].strip('_')
                    self.assertNotEqual(owner, 'store', f'{path.name}:{node.lineno}')
