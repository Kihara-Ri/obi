"""对外售价（askPrice）：导出清单里个别专辑手动定的价，批量存到专辑上，清空即删除，非法值拒绝，其他字段不受影响。"""
import tempfile
import unittest
from pathlib import Path

from domain import ValidationError
from tools.seed_samples import seed, open_store


class AskPriceTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        root = Path(self.tmp.name)
        self.ids = seed(root / 'source')
        self.store = open_store(root / 'source')

    def record(self, key):
        return next(r for r in self.store.state()['records'] if r['id'] == self.ids[key])

    def test_batch_set_then_clear(self):
        a, b = self.record('dsotm-jp'), self.record('wywh')
        self.store.save({'items': [{'id': a['id'], 'revision': a['revision'], 'askPrice': '199'},
                                   {'id': b['id'], 'revision': b['revision'], 'askPrice': '88.5'}]})
        a2, b2 = self.record('dsotm-jp'), self.record('wywh')
        self.assertEqual((a2['askPrice'], b2['askPrice']), ('199.00', '88.50'))
        self.assertEqual({k: v for k, v in a2.items() if k not in ('askPrice', 'revision')},
                         {k: v for k, v in a.items() if k != 'revision'})
        self.store.save({'items': [{'id': a2['id'], 'revision': a2['revision'], 'askPrice': ''}]})
        self.assertNotIn('askPrice', self.record('dsotm-jp'))

    def test_rejects_invalid(self):
        a = self.record('dsotm-jp')
        for bad in ('-1', 'abc'):
            with self.assertRaises(ValidationError):
                self.store.save({'id': a['id'], 'revision': a['revision'], 'askPrice': bad})


if __name__ == '__main__':
    unittest.main()
