"""后台预取队列与限流退避。"""
import threading
from .rules import SourceUnavailableError


class PrewarmQueue:
    # ── 后台预取 ──
    def _unbound_artists(self):
        with self.store.transaction() as db:
            artists = {r['artist'] for r in self.store.rows(db, 'records') if r.get('artist')}
        return sorted(artists - set(self.store.artist_identities()))

    def enqueue_prewarm(self, artists=None):
        """把未绑定艺人排入后台预取队列；artists=None 表示按账本全量扫描。

        由路由在账本写入后（保存/导入/恢复）与服务启动时调用；同步扫描、
        异步取数，绝不阻塞请求。已在队列或处于重试等待期的艺人不重复入队。
        """
        if not self.prewarm_enabled: return 0
        names = list(artists) if artists is not None else self._unbound_artists()
        added = 0
        with self._prewarm_lock:
            now = self._clock()
            for name in names:
                if not isinstance(name, str) or not 1 <= len(name.strip()) <= 500: continue
                name = name.strip()
                if (name in self._prewarm_queued
                        or self._prewarm_next.get(name, 0) > now): continue
                self._prewarm_queued.add(name)
                self._prewarm_queue.append(name)
                added += 1
        if added: self._prewarm_wake.set()
        return added

    def start_prewarm(self):
        """启动后台工作线程（服务入口调用一次；测试直接驱动 _prewarm_step）。"""
        if self._prewarm_thread is not None: return
        self.enqueue_prewarm()  # 启动即补齐存量未绑定艺人
        thread = threading.Thread(target=self._prewarm_loop,
                                  name='artist-prewarm', daemon=True)
        self._prewarm_thread = thread
        thread.start()

    def _prewarm_loop(self):
        while True:
            self._prewarm_wake.wait(30)  # 周期唤醒：冷却结束或重试期到的项能被继续处理
            worked = False
            while self._prewarm_step():
                worked = True
                self._sleep(self.prewarm_gap)
            if not worked: self._prewarm_wake.clear()

    def _prewarm_step(self):
        """处理一个排队项（线程循环与测试共用）；返回是否处理了。
        来源限流冷却中不消耗队列（推迟到冷却后），失败按来源状态分级退避。"""
        with self._prewarm_lock:
            name = self._prewarm_queue.pop(0) if self._prewarm_queue else None
        if name is None: return False
        if self.mb.in_cooldown():
            with self._prewarm_lock:
                self._prewarm_queue.insert(0, name)  # 冷却中：原样放回，稍后再来
            return False
        try:
            self._prewarm_job(name)
            print(f'[艺人预取] {name}：完成', flush=True)
        except Exception as exc:
            print(f'[艺人预取] {name}：暂未完成（{exc}），稍后重试', flush=True)
        finally:
            # 限流刚发生（冷却中）说明来源正挤：短退避紧跟冷却结束；其余失败按常规退避
            retry = self.prewarm_retry_short if self.mb.in_cooldown() else self.prewarm_retry
            with self._prewarm_lock:
                self._prewarm_queued.discard(name)
                self._prewarm_next[name] = self._clock() + retry
        return True

    def _prewarm_job(self, name):
        if self._binding(name): return  # 用户已先确认（或上轮已绑定）
        result = self.resolve(name)     # 证据充分时这里会自动绑定
        print(f'[艺人预取] {name}：解析 → {result["status"]}（候选 {len(result.get("candidates") or [])}）', flush=True)
        if result['status'] == 'unavailable':
            raise SourceUnavailableError(result.get('error') or 'unavailable')
        if not self._binding(name): return  # ambiguous/not_found：等用户确认，不自动补资料
        self.profile(name)          # 资料缓存（fresh 即零网络）
        self._prefetch_catalog(name)  # 完整目录快照（已完整即零网络）
        records = self._live_records(name)
        for _ in range(16):         # 副本发行版 → 作品（已核对即零网络）
            remaining, error = self.releases.check(records)
            if error or not remaining: break

    def _prefetch_catalog(self, name):
        """按轮次把目录读到完整为止；已有完整快照时一次网络都不发。"""
        offset, round_id = 0, None
        for _ in range(64):  # 来源异常时由 roundError/409 终止，不无限追页
            page = self.catalog(name, offset, refresh=False, round_id=round_id)
            if page.get('status') == 'needs_resolution' or page.get('complete'): return
            round_id = page.get('roundId') or round_id
            offset = page.get('nextOffset')
            if offset is None: return
