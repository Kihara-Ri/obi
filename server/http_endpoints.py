"""应用 HTTP 路由声明，POST 同时声明访问与锁策略。"""
from . import archive, cover_store
from server.auth import oauth_api as oauth, oauth_device_api as device
from .activity import api_activity, api_review
from server.catalog.cd_catalog import api_cd_catalog, authorize_cd_catalog
from server.auth.client_api import api_client_issue, api_client_revoke, api_client_rotate, api_client_scopes, api_clients
from server.inventory.collection_api import api_purchased_copies, authorize_collection_read
from server.catalog.discogs_settings import api_discogs, api_discogs_token
from server.inventory.domestic_inventory import PATH as DOMESTIC, api_domestic_inventory, authorize_inventory
from server.handlers.http_artists import api_artists_artwork, api_artists_bind, api_artists_catalog, api_artists_profile
from server.handlers.http_artists import api_artists_release_check, api_artists_resolve, api_artists_work_link
from server.handlers.http_artists import api_artists_work_unlink
from server.handlers.http_catalog import api_album_about, api_album_search, api_album_versions, api_barcode_lookup
from server.handlers.http_catalog import api_catalog_artist_works, api_catalog_artists, api_catalog_number_lookup, api_release
from server.handlers.http_catalog import api_verify_barcode
from server.handlers.http_ledger import api_bulk, api_listing_details, api_modules, api_record_correction, api_record_metadata
from server.handlers.http_ledger import api_records, api_reservations, api_restore, api_restore_archive, api_sale_action
from server.handlers.http_ledger import api_sale_update, api_sales, api_shipment_action, api_shipment_update, api_shipments
from server.handlers.http_ledger import api_showcase_groups, api_stage_photo
from server.handlers.http_media import api_cover, api_covers_download, api_covers_fallback, api_covers_search, api_engine_asset
from server.handlers.http_media import api_engine_install, api_engine_plugin, api_engine_uninstall, api_photo
from server.handlers.http_media import api_release_front_cover, api_twin_accessories, api_twin_asset, api_twin_disc_calibration
from server.handlers.http_media import api_twin_model_asset, api_twin_review_asset, api_twin_source_preview, api_twins
from server.handlers.http_system import api_album_favorite, api_album_favorites, api_auth_setup, api_backup, api_export
from server.handlers.http_system import api_health, api_login, api_logout, api_prepare_rates, api_purchase_draft_discard
from server.handlers.http_system import api_rate, api_shop_brand_icon, api_shop_brands, api_shop_retry, api_state
from server.handlers.http_system import api_sync_changes
from server.insights.insight_api import api_insight_evaluate, api_insight_profile, api_insight_release, authorize_insight
from server.listing.listing_agent import api_agent_package, authorize_listing_agent
from server.listing.listing_photos import api_photo_archive
from server.mcp.mcp_files import PATH as MCP_PACKAGE, api_mcp_package, open_access
from server.mcp.mcp_uploads import PATH as MCP_PHOTO, access as photo_access, api_mcp_photo
from server.mcp.mcp_server import api_mcp, authorize_mcp
from server.trading.trading_agent import api_listing_receipt, api_order_settlement, api_paid_order, authorize_trading_agent
from photo_uploads import MAX_BYTES


GET = {
    '/api/health': api_health,
    '/api/state': api_state,
    '/api/sync/changes': api_sync_changes,
    '/api/album-favorites': api_album_favorites,
    '/api/rate': api_rate,
    '/api/shop-brands': api_shop_brands,
    '/api/backup': api_backup,
    '/api/covers/artwork': cover_store.api_artwork,
    '/api/artists/profile': api_artists_profile,
    '/api/artists/catalog': api_artists_catalog,
    '/api/export': api_export,
    '/api/release-details': api_release,
    '/api/catalog/front-cover': api_release_front_cover,
    '/api/photos/archive': api_photo_archive,
    '/api/plugins/album-engine': api_engine_plugin,
    '/api/twins': api_twins,
    '/api/clients/activity': api_activity,
    '/api/clients': api_clients,
    '/api/settings/discogs': api_discogs,
    oauth.RESOURCE_METADATA: oauth.resource_metadata,
    oauth.APP_METADATA: oauth.app_metadata,
    oauth.SERVER_METADATA: oauth.server_metadata,
    oauth.AUTHORIZE: oauth.authorize,
    '/api/oauth/consent': oauth.consent_request,
    '/api/oauth/grants': oauth.grants,
}
PUBLIC_GET = {  # 免登录（监控与部署探测）
    '/api/health',
    oauth.RESOURCE_METADATA, oauth.APP_METADATA, oauth.SERVER_METADATA, oauth.AUTHORIZE,
    '/api/oauth/consent',  # Handler checks the enrolled owner's session before exposing the request.
}
NAVIGATION_GET = {oauth.AUTHORIZE}
GET_PREFIX = {  # 带路径参数的接口
    '/api/photo/': api_photo,
    '/api/cover/': api_cover,
    '/api/shop-brand-icon/': api_shop_brand_icon,
    '/api/artists/artwork/': api_artists_artwork,
    '/api/plugins/album-engine/assets/': api_engine_asset,
    '/api/twin-model-assets/': api_twin_model_asset,
    '/api/twin-assets/': api_twin_asset,
    '/api/twin-review-assets/': api_twin_review_asset,
    '/api/twin-source-preview/': api_twin_source_preview,
}
TOKEN_GET = {
    '/api/listing/agent/package': (api_agent_package, authorize_listing_agent),
    '/api/collection/purchases': (api_purchased_copies, authorize_collection_read),
    '/api/collection/cd-albums': (api_cd_catalog, authorize_cd_catalog),
    DOMESTIC: (api_domestic_inventory, authorize_inventory),
    '/api/insight/profile': (api_insight_profile, authorize_insight),
    '/api/insight/releases': (api_insight_release, authorize_insight),
    MCP_PACKAGE: (api_mcp_package, open_access),   # 签名下载链接本身即凭据（D-051）
}
POST = {
    # path: (处理函数, 会话登录布尔值或独立鉴权函数, 需要 WRITE_LOCK)
    '/api/rates/prepare': (api_prepare_rates, True, False),
    '/api/login': (api_login, False, False),
    '/api/setup': (api_auth_setup, False, False),
    '/api/logout': (api_logout, True, False),
    '/api/listing/details': (api_listing_details, True, True),
    '/api/listing/agent/receipts': (api_listing_receipt, authorize_trading_agent, True),
    '/api/trading/agent/orders': (api_paid_order, authorize_trading_agent, True),
    '/api/trading/agent/settlements': (api_order_settlement, authorize_trading_agent, True),
    '/api/insight/evaluate': (api_insight_evaluate, authorize_insight, False),
    '/mcp': (api_mcp, authorize_mcp, False),        # MCP 入口；写入工具自己持锁（D-051）
    oauth.REGISTER: (oauth.register, False, False),
    '/oauth/device/start': (device.start, False, False),
    '/oauth/device/poll': (device.poll, False, False),
    '/api/oauth/wanted-edit': (device.edit, False, True),
    '/api/oauth/device': (device.consent, False, False),
    oauth.TOKEN: (oauth.token, False, False),
    oauth.REVOKE: (oauth.revoke_token, False, False),
    '/api/oauth/consent': (oauth.consent_decision, False, False),
    '/api/oauth/grants/revoke': (oauth.revoke_grant, True, False),
    '/api/settings/discogs': (api_discogs_token, True, False),   # Discogs 访问令牌：核对后存 credentials/discogs.token
    '/api/clients/review': (api_review, True, False),
    '/api/clients/issue': (api_client_issue, True, False),      # 调用方令牌：agent_clients 自带锁（D-052）
    '/api/clients/rotate': (api_client_rotate, True, False),
    '/api/clients/scopes': (api_client_scopes, True, False),
    '/api/clients/revoke': (api_client_revoke, True, False),
    '/api/catalog/barcode': (api_barcode_lookup, True, False),
    '/api/catalog/barcode/verify': (api_verify_barcode, True, False),
    '/api/catalog/number': (api_catalog_number_lookup, True, False),
    '/api/catalog/search': (api_album_search, True, False),
    '/api/catalog/artists': (api_catalog_artists, True, False),
    '/api/catalog/artist-works': (api_catalog_artist_works, True, False),
    '/api/catalog/versions': (api_album_versions, True, False),
    '/api/catalog/about': (api_album_about, True, False),
    '/api/shops/retry': (api_shop_retry, True, False),
    '/api/covers/search': (api_covers_search, True, False),
    '/api/covers/download': (api_covers_download, True, False),
    '/api/covers/fallback': (api_covers_fallback, True, False),
    '/api/artists/resolve': (api_artists_resolve, True, False),
    '/api/artists/bind': (api_artists_bind, True, False),
    '/api/artists/work-link': (api_artists_work_link, True, False),
    '/api/artists/work-unlink': (api_artists_work_unlink, True, False),
    '/api/artists/release-check': (api_artists_release_check, True, False),
    '/api/records': (api_records, True, False),            # 自己在落库时持锁（发行版核对在锁外联网）
    '/api/records/metadata': (api_record_metadata, True, False),
    '/api/records/correction': (api_record_correction, True, True),
    '/api/album-favorites': (api_album_favorite, True, True),
    '/api/purchase-drafts/discard': (api_purchase_draft_discard, True, True),
    '/api/bulk': (api_bulk, True, True),
    '/api/sales': (api_sales, True, False),
    '/api/sale-action': (api_sale_action, True, True),
    '/api/sale-update': (api_sale_update, True, False),
    '/api/shipments': (api_shipments, True, False),
    '/api/shipment-action': (api_shipment_action, True, True),
    '/api/shipment-update': (api_shipment_update, True, False),
    '/api/restore': (api_restore, True, True),
    '/api/modules': (api_modules, True, True),
    '/api/showcase/groups': (api_showcase_groups, True, True),
    '/api/reservations': (api_reservations, True, False),
    '/api/plugins/album-engine/install': (api_engine_install, True, True),
    '/api/plugins/album-engine/uninstall': (api_engine_uninstall, True, True),
    '/api/twins/accessories': (api_twin_accessories, True, True),
    '/api/twins/disc-calibration': (api_twin_disc_calibration, True, True),
}

UPLOAD = {
    # path: (处理函数, 大小上限, 会话登录 True 或独立鉴权函数)
    '/api/restore-archive': (api_restore_archive, archive.MAX_UPLOAD, True),
    '/api/photos/stage': (api_stage_photo, MAX_BYTES, True),
    MCP_PHOTO: (api_mcp_photo, MAX_BYTES, photo_access),   # 限时地址本身即凭据
}
