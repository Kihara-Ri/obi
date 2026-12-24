"""艺人服务入口。各操作共用同一实例的锁、缓存、时钟和资料来源。"""
import json
import threading
import time
from pathlib import Path
from domain import ValidationError
from storage import uid
from server.artists.artist_releases import ReleaseGroupIndex
from .rules import (
    PROFILE_TTL, ROUND_TTL, MISS_TTL, AMBIGUOUS_TTL, ARTWORK_TTL, ARTWORK_MISS_TTL, FAIL_SUPPRESS,
    RESOLVE_BUDGET, MAX_TITLE_PROBES, SEARCH_LIMIT, PAGE_LIMIT, HOLDING_STATUSES,
    SourceUnavailableError, strict_key, category_of, normalize_artist, normalize_work,
    work_sort_key, _image_ext,
)
from .identity import IdentityResolution
from .profile import ArtistProfile
from .catalog import WorkCatalog
from .artwork import WorkArtwork
from .prewarm import PrewarmQueue


class ArtistService(IdentityResolution, ArtistProfile, WorkCatalog, WorkArtwork, PrewarmQueue):
    resolve_budget = RESOLVE_BUDGET

    def __init__(self, store, mb, covers, write_lock=None,
                 clock=time.monotonic, sleep=time.sleep, wall=time.time):
        self.store = store
        self.mb = mb
        self.covers = covers
        self.write_lock = write_lock or threading.Lock()
        self._clock = clock
        self._sleep = sleep
        self._wall = wall
        self.cache_dir = Path(store.path).parent / 'artist-cache'
        # 相同资料/相同目录页的并发请求合并：一次点击只产生一次外网请求
        self._inflight_lock = threading.Lock()
        self._inflight = {}
        # 临时失败抑制（内存即可：重启后多试一次无害）
        self._suppress = {}
        # CAA 目录请求的自有节流（coverartarchive.org 不在 ws/2 客户端管辖内）
        self._caa_lock = threading.Lock()
        self._caa_last = float('-inf')
        # 本地目录缓存中出现过的作品 ID（懒构建；快照写入后失效）
        self._known_lock = threading.Lock()
        self._known = None
        self.releases = ReleaseGroupIndex(self)  # 副本发行版 → 作品的精确对应（缓存）
        # ── 后台预取：库内出现未绑定艺人时自动解析/缓存，用户打开抽屉即有所需资料 ──
        # 队列只存名字；重试节奏在内存（重启后由「未绑定名单」扫描自然重建）
        self.prewarm_enabled = True          # 测试可整体关掉
        self.prewarm_retry = 900.0           # 单个艺人失败后的最早重试间隔（秒）
        self.prewarm_retry_short = 75.0      # 限流冷却跟随退避：冷却结束即重试
        self.prewarm_gap = 2.0               # 艺人之间的额外间隔（配合客户端 1.1s 节流）
        self._prewarm_lock = threading.Lock()
        self._prewarm_queue = []
        self._prewarm_queued = set()
        self._prewarm_next = {}              # artist → 最早重试时刻（clock 口径）
        self._prewarm_wake = threading.Event()
        self._prewarm_thread = None

    # ── 基础工具 ──
    def _records_of(self, name):
        with self.store.transaction() as db:
            return [r for r in self.store.rows(db, 'records') if r.get('artist') == name]

    def _check_artist(self, artist):
        if not isinstance(artist, str): raise ValidationError('艺人名不正确')
        name = artist.strip()
        if not 1 <= len(name) <= 500: raise ValidationError('艺人名长度应为 1–500 字')
        if not self._records_of(name): raise ValidationError('库内没有这位艺人的专辑')
        return name

    def _binding(self, name):
        return self.store.artist_identities().get(name)

    def _read_json_file(self, path):
        try:
            data = json.loads(path.read_text(encoding='utf-8'))
        except (OSError, ValueError, UnicodeError):
            return None  # 缓存损坏：忽略并按缺失重建，不影响绑定、账本或启动
        return data if isinstance(data, dict) else None

    def _write_json_file(self, path, data):
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_name(f'{path.name}.{uid()}.tmp')  # 并发合并后可能多方写同一目标：tmp 必须唯一
        tmp.write_text(json.dumps(data, ensure_ascii=False), encoding='utf-8')
        tmp.replace(path)

    def _fresh(self, entry, ttl):
        return isinstance(entry.get('ts'), (int, float)) and self._wall() - entry['ts'] < ttl

    def _single(self, key, fn):
        """同 key 并发请求合并：第一个执行，其余等待共享结果。"""
        with self._inflight_lock:
            entry = self._inflight.get(key)
            if entry is None:
                entry = (threading.Event(), {})
                self._inflight[key] = entry
                owner = True
            else:
                owner = False
        if not owner:
            entry[0].wait(120)
            if 'error' in entry[1]: raise entry[1]['error']
            return entry[1]['value']
        try:
            value = fn()
            entry[1]['value'] = value
            return value
        except BaseException as exc:
            entry[1]['error'] = exc
            raise
        finally:
            with self._inflight_lock:
                self._inflight.pop(key, None)
            entry[0].set()

    def _suppressed(self, key):
        deadline = self._suppress.get(key)
        return deadline is not None and self._clock() < deadline

    def _mark_suppress(self, key):
        self._suppress[key] = self._clock() + FAIL_SUPPRESS

    @staticmethod
    def _state(fetched_at=None, cache='missing', refresh_suggested=False, error=None):
        return {'fetchedAt': fetched_at, 'cache': cache,
                'refreshSuggested': refresh_suggested, 'error': error}
