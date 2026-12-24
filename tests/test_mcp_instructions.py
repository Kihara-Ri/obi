"""总说明不得被客户端截断；点名的工具真实存在，细则确实写在那个工具里。"""
import re
import unittest

from server.mcp import mcp_instructions as m, mcp_prompts, mcp_receipts, mcp_xianyu
from server import mcp_tools
from server.mcp.mcp_wanted_flow import INSTRUCTIONS as WANTED
from server.reservations.wanted_cover_review import GUIDE as COVERS
from tools import obi_codex

CLIENT_LIMIT = 2048   # Claude Code 对服务器说明和单个工具说明的截断长度


class Instructions(unittest.TestCase):
    def test_fits_client_limit(self):
        for text in (m.INSTRUCTIONS, m.NATIVE_INSTRUCTIONS):
            self.assertLessEqual(len(text), m.LIMIT)
        for native in (False, True):
            for tool in mcp_tools.TOOLS:
                with self.subTest(tool=tool['name'], native=native):
                    self.assertLessEqual(len(mcp_tools.describe(tool, native=native)['description']), CLIENT_LIMIT)

    def test_named_tools_exist(self):
        for name in re.findall(r'[a-z]+(?:_[a-z]+)+', m.INSTRUCTIONS):
            self.assertIn(name, mcp_tools.BY_NAME)

    def test_details_live_in_the_named_tool(self):
        for name, guide in (('get_operation_receipts', mcp_receipts.GUIDE), ('get_xianyu_sync_status', mcp_xianyu.GUIDE),
                            ('get_listing_package', mcp_prompts.LISTING_STYLE), ('resolve_albums', WANTED),
                            ('record_listing_receipt', mcp_prompts.XIANYU_BROWSER), ('add_wanted', COVERS)):
            self.assertIn(guide, mcp_tools.BY_NAME[name]['description'])

    def test_native_clients_are_not_sent_to_cards(self):
        for name in ('show_choices', 'show_find', 'choose_wanted_target'):
            self.assertIn(name, m.INSTRUCTIONS)
            self.assertNotIn(name, m.NATIVE_INSTRUCTIONS)
        self.assertIn('原生选项框', m.NATIVE_INSTRUCTIONS)

    def test_local_adapter_fits_too(self):
        class Client:
            root, scope = 'https://obi.example', ''
        for repair, library in ((False, False), (True, False), (False, True)):
            Client.repair, Client.library = repair, library
            reply = obi_codex.dispatch(Client, dict(method='initialize', params={}))
            self.assertLessEqual(len(reply['result']['instructions']), CLIENT_LIMIT)


if __name__ == '__main__':
    unittest.main()
