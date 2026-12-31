"""页面拿到的上架文案带待复核标记、不带内部指纹。"""
import unittest

from server.listing.listing_context import copy_basis
from server.sync.state_sync import _readable


class ListingCopyStateTests(unittest.TestCase):
    def test_copy_is_readable_and_flags_changes(self):
        record = dict(id='a', title='样本专辑', artist='样本艺人', releaseInfo={}, photoCount=0)
        record['salesCopy'] = dict(title='标题', body='正文', basis=copy_basis(record))
        shown = _readable({'records': [dict(record)]})['records'][0]['salesCopy']
        self.assertEqual(shown, dict(title='标题', body='正文', needsReview=False))
        changed = dict(record, photoCount=1)
        self.assertTrue(_readable({'records': [changed]})['records'][0]['salesCopy']['needsReview'])


if __name__ == '__main__':
    unittest.main()
