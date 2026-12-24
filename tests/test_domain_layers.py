"""领域层必须可独立导入，调用方仍可经 domain 使用原有规则。"""
import ast
from pathlib import Path
import unittest

import domain
from vendor.album_data.errors import ConflictError as EngineConflictError

ROOT = Path(__file__).resolve().parents[1]


class DomainLayers(unittest.TestCase):
    def test_dependencies(self):
        # 同时检查函数内导入，避免延迟导入掩盖反向依赖。
        paths = [ROOT / 'domain.py', *ROOT.glob('domain_*.py')]
        modules = {path.stem for path in paths}
        graph = {}
        for path in paths:
            imports = set()
            for node in ast.walk(ast.parse(path.read_text())):
                if isinstance(node, ast.Import):
                    imports.update(alias.name.split('.')[0] for alias in node.names)
                elif isinstance(node, ast.ImportFrom):
                    imports.add((node.module or '').split('.')[0])
            forbidden = {'app', 'server', 'storage', 'domain'}
            self.assertFalse(imports & forbidden, (path.name, imports & forbidden))
            graph[path.stem] = imports & modules

        def visit(name, stack):
            self.assertNotIn(name, stack, ' -> '.join((*stack, name)))
            for dependency in graph[name]:
                visit(dependency, (*stack, name))

        for name in graph:
            visit(name, ())

    def test_shared_exceptions(self):
        self.assertTrue(issubclass(domain.ConflictError, EngineConflictError))
        self.assertTrue(issubclass(domain.ConflictError, domain.ValidationError))
        for rule, value in (
            (domain.clean_record, {}),
            (domain.clean_release_info, None),
            (domain.clean_modules, {}),
            (domain.clean_listing, None),
            (domain.number, 'invalid'),
        ):
            with self.subTest(rule=rule.__name__), self.assertRaises(domain.ValidationError):
                rule(value)
        with self.assertRaises(domain.ValidationError):
            domain.allocate('1.00', [])
