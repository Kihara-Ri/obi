"""三端共用介质、状态和金额样例。pythonMedium 记录历史 Unicode 词边界差异。"""
import json
from pathlib import Path
import unittest

import domain


class SharedContracts(unittest.TestCase):
    def test_shared_formats(self):
        path = Path(__file__).resolve().parents[1] / 'contracts/media.json'
        for item in json.loads(path.read_text()):
            with self.subTest(item=item):
                self.assertEqual(domain.medium_of(item['format']) or None, item.get('pythonMedium', item['medium']))
                self.assertEqual(domain.digital_release({'format': item['format']}), item.get('digital', False))

    def test_ledger_wire_contract(self):
        from storage import RECORD_STATUS_NAMES
        data = json.loads((Path(__file__).resolve().parents[1] / 'contracts/ledger.json').read_text())
        self.assertEqual(set(data['statuses']), set(domain.STATUSES))
        self.assertEqual(data['statuses'], RECORD_STATUS_NAMES)
        for case in data['money']:
            number = domain.number(case['value'], optional=True)
            self.assertEqual(None if number is None else domain.money(number), case['wire'])
