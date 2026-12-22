"""人能做的每个写操作，都要有对应的 MCP 工具，或写明为什么没有。新增人工操作时这里会先报错。"""
import inspect
import re
import unittest

import domain_reservation_ops
from server.http_endpoints import POST, UPLOAD
from server.mcp_tools import BY_NAME
from storage import RECORD_METADATA_FIELDS, Store

# 人工接口 -> 完成同一件事的工具
TOOLS = {
    '/api/records': 'record_purchases manage_purchase', '/api/records/metadata': 'update_edition',
    '/api/records/correction': 'correct_record_metadata', '/api/bulk': 'manage_copies', '/api/listing/details': 'manage_copies',
    '/api/purchase-drafts/discard': 'manage_purchase', '/api/sales': 'manage_sale', '/api/sale-action': 'manage_sale',
    '/api/sale-update': 'manage_sale', '/api/shipments': 'manage_shipment', '/api/shipment-action': 'manage_shipment',
    '/api/shipment-update': 'manage_shipment', '/api/reservations': 'manage_customer prepare_wanted add_wanted edit_wanted',
    '/api/covers/search': 'search_covers', '/api/covers/download': 'update_edition', '/api/covers/fallback': 'search_covers',
    '/api/catalog/barcode': 'search_editions', '/api/catalog/barcode/verify': 'search_editions', '/api/catalog/number': 'search_editions',
    '/api/catalog/search': 'search_albums', '/api/catalog/artists': 'search_albums', '/api/catalog/artist-works': 'search_albums',
    '/api/catalog/versions': 'get_album_details', '/api/catalog/about': 'get_album_details',
    '/api/listing/agent/receipts': 'record_listing_receipt', '/api/trading/agent/orders': 'record_paid_order',
    '/api/photos/stage': 'start_photo_upload', '/api/mcp/photo': 'start_photo_upload',
    '/api/artists/resolve': 'get_artist manage_collection', '/api/artists/release-check': 'get_artist',
    '/api/trading/agent/settlements': 'record_settlement', '/api/insight/evaluate': 'evaluate_candidates',
}
# 只由本人操作：能给自己加权限、换凭据或覆盖整个账本
OWNER = {'/api/login', '/api/setup', '/api/logout', '/api/settings/discogs', '/api/clients/review', '/api/clients/issue',
         '/api/clients/rotate', '/api/clients/scopes', '/api/clients/revoke', '/api/oauth/wanted-edit', '/api/oauth/device',
         '/api/oauth/consent', '/api/oauth/grants/revoke', '/api/restore', '/api/restore-archive',
         '/api/plugins/album-engine/install', '/api/plugins/album-engine/uninstall'}
# 协议与内部准备步骤，不是人的业务操作
PROTOCOL = {'/mcp', '/oauth/register', '/oauth/token', '/oauth/revoke', '/oauth/device/start', '/oauth/device/poll', '/api/rates/prepare'}
TOOLS.update(dict.fromkeys((
    '/api/artists/bind', '/api/artists/work-link', '/api/artists/work-unlink', '/api/album-favorites', '/api/showcase/groups',
    '/api/modules', '/api/shops/retry', '/api/twins/accessories', '/api/twins/disc-calibration'), 'manage_collection'))
# 委托命令 -> 工具里的动作；None 表示由委托专用工具或不带 action 的写法完成
RESERVATION = {'save_person': 'edit_person', 'save_order': 'edit_order', 'save_item': 'edit_item', 'delete_person': 'delete_person',
               'delete_order': 'delete_order', 'delete_item': 'delete_item', 'new_order': None, 'add_items': None,
               'found': None, 'unlink': None}


def actions(tool):
    return set(BY_NAME[tool]['inputSchema']['properties']['input']['properties']['action']['enum'])


class Parity(unittest.TestCase):
    def test_every_route_is_accounted_for(self):
        groups = [set(TOOLS), OWNER, PROTOCOL]
        self.assertEqual(set(POST) | set(UPLOAD), set().union(*groups))
        self.assertEqual(sum(map(len, groups)), len(set().union(*groups)))
        for names in TOOLS.values():
            self.assertLessEqual(set(names.split()), set(BY_NAME))

    def test_every_ledger_action_has_a_tool_action(self):
        for method, tool in (('bulk', 'manage_copies'), ('sale_action', 'manage_sale'), ('shipment_action', 'manage_shipment')):
            found = set(re.findall(r"action==\'(\w+)\'", inspect.getsource(getattr(Store, method))))
            self.assertGreaterEqual(len(found), 3, method)
            self.assertEqual(found - actions(tool), set(), method)

    def test_every_reservation_command_has_a_tool_action(self):
        self.assertEqual(set(domain_reservation_ops.FIELDS), set(RESERVATION))
        self.assertEqual({v for v in RESERVATION.values() if v}, actions('manage_customer'))

    def test_every_copy_field_can_be_edited(self):
        details = set(BY_NAME['manage_copy_details']['inputSchema']['properties']['input']['properties']) - {'id', 'revision', 'photos'}
        edition = {'title', 'artist', 'cover', 'coverSource', 'version', 'pressing', 'obi', 'releaseInfo'}   # update_edition
        self.assertEqual(details | edition, set(RECORD_METADATA_FIELDS))


if __name__ == '__main__':
    unittest.main()
