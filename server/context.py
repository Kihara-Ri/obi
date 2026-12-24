"""每个服务器实例注入的依赖集合，路由函数只通过它访问业务模块。"""
from dataclasses import dataclass, field
from threading import Lock
from typing import Any, Optional

from .activity import Journal
from server.sync.state_sync import StateCache
from server.sync.sync_feed import SyncFeed
from server.operations.operation_refs import References


class PendingWrites:
    """同一实例的在途 key；锁只保护登记与释放，远程核对等操作不占锁。"""
    def __init__(self):
        self.lock = Lock()
        self.keys = set()

    def claim(self, key):
        with self.lock:
            if key in self.keys:
                return False
            self.keys.add(key)
            return True

    def release(self, key):
        with self.lock:
            self.keys.remove(key)


@dataclass
class Services:
    store: Any                       # storage.Store —— 专辑/销售/包裹持久化
    auth: Optional[Any] = None       # security.Auth —— None 表示本机模式不启用登录
    backups: Optional[Any] = None    # backups.Backups —— 状态展示于 /api/state
    covers: Optional[Any] = None     # covers.CoverService —— /api/covers/*
    rates: Optional[Any] = None      # rates.RateService —— /api/rate
    releases: Optional[Any] = None   # release_catalog.ReleaseCatalog —— 条码 / 唱片编号检索与发行版详情
    artists: Optional[Any] = None    # artists.ArtistService —— 艺人资料与作品目录
    public_origin: Optional[str] = None  # 反向代理场景下放行的 HTTPS 根地址
    twins: Optional[Any] = None       # 手动触发的数字实体 skill agent
    shops: Optional[Any] = None       # 新购买渠道商家图标自动发现
    plugins: Optional[Any] = None     # Optional installed Album Engine lifecycle
    catalog_art: Optional[Any] = None # Core exact-edition artwork, independent of engine
    cover_store: Optional[Any] = None  # 可重建的外部专辑图片缓存
    state_cache: Any = field(default_factory=StateCache)  # 上一份 /api/state，按库与汇率指纹复用
    agent_clients: Optional[Any] = None  # agent_clients.ClientRegistry —— 按调用方与权限授权，热加载（D-050）
    auth_setup: Optional[Any] = None  # auth_setup.AuthSetup —— 新公网实例首次绑定
    oauth: Optional[Any] = None      # Owns MCP client registrations and authorization grants.
    lookup_cache: Optional[Any] = None  # lookup_cache.LookupCache —— 搜索过的资料存盘（首次用时建）
    wanted_review_all: bool = False
    wanted_allow_edits: bool = True
    operation_refs: References = field(default_factory=References)
    pending_writes: PendingWrites = field(default_factory=PendingWrites)
    sync_feed: SyncFeed = field(init=False)  # 派生状态的持久游标，与账本同目录

    journal: Journal = field(init=False)

    def __post_init__(self):
        self.journal = Journal(self.store.path.parent)
        self.sync_feed = SyncFeed(self.store.path.with_name('sync-index.sqlite3'))
