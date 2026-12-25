"""Check Swift package and SQLite boundaries even on Linux CI without Xcode."""
from pathlib import Path
import re
import unittest

IOS = Path(__file__).resolve().parents[1] / 'ios'
KIT = IOS / 'ObiKit'
SOURCES = KIT / 'Sources'
STORAGE = SOURCES / 'ObiLocal' / 'Storage'
IMPORT = re.compile(r'^\s*(?:@\w+\s+|(?:public|internal|package|private)\s+)*import\s+(\w+)', re.M)
TARGET = re.compile(r'\.target\(\s*name:\s*"(\w+)"(?:,\s*dependencies:\s*\[([^\]]*)\])?\s*\)')
SQL = re.compile(r'\b(?:SELECT\s+.+?\s+FROM|INSERT\s+(?:OR\s+\w+\s+)?INTO|UPDATE\s+\w+\s+SET|'
                 r'DELETE\s+FROM|CREATE\s+TABLE|BEGIN\s+IMMEDIATE)\b', re.I)


class IOSArchitecture(unittest.TestCase):
    def test_declared_dependencies_match_imports(self):
        manifest = (KIT / 'Package.swift').read_text()
        targets = {name: set(re.findall(r'"(\w+)"', deps)) for name, deps in TARGET.findall(manifest)}
        self.assertEqual(set(targets), {d.name for d in SOURCES.iterdir() if d.is_dir()})
        for name, declared in targets.items():
            used = set()
            for file in (SOURCES / name).rglob('*.swift'):
                source = file.read_text()
                imports = set(IMPORT.findall(source))
                self.assertFalse(imports & {'SwiftUI', 'UIKit', 'Obi'}, file)
                self.assertLessEqual(len(source.splitlines()), 200, file)
                used.update(i for i in imports if i.startswith('Obi'))
            self.assertEqual(used, declared, name)
            if name != 'ObiSync':
                self.assertFalse(used & {'ObiSync', 'ObiLocal'}, name)
        for name in ('ObiCore', 'ObiNetwork'):
            self.assertFalse(targets[name])
        self.assertEqual(targets['ObiShelf'], {'ObiCore'})

    def test_only_storage_uses_sqlite(self):
        for file in [*SOURCES.rglob('*.swift'), *(IOS / 'Obi').rglob('*.swift')]:
            if STORAGE in file.parents:
                continue
            source = file.read_text()
            self.assertNotRegex(source, SQL, file)
            self.assertNotRegex(source, r'\b(?:SQLite3|LocalDatabase|SQLValue|sqlite3_\w+)\b|\bstore\.db\b', file)

    def test_application_uses_sync_for_offline_access(self):
        for file in (IOS / 'Obi').rglob('*.swift'):
            self.assertFalse(set(IMPORT.findall(file.read_text())) & {'ObiLocal', 'SQLite3'}, file)
        project = (IOS / 'Obi.xcodeproj/project.pbxproj').read_text()
        self.assertNotIn('productName = ObiLocal;', project)
