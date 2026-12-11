// App 界面观察的账本模型：本地副本、同步阶段、写操作队列。接口由审查者定稿，实现由 W2-A 填写。
import Foundation
import Observation
import ObiCore
import ObiNetwork

/// 一个已登录服务器的本地账本。界面只读它的属性、调用它的方法；所有状态改动在主线程发布。
///
/// - 启动时先从磁盘读出上次的副本和队列（离线也能立刻浏览），再在后台刷新。
/// - `refresh()`：先按顺序发送队列，再按游标拉增量并应用；失败按 `SyncPhase` 归类，不抛给界面。
/// - `enqueue`：写操作先落盘再尝试发送，返回时已持久化；断网时留在队列里。
@MainActor @Observable
public final class LedgerModel {
    /// 当前本地副本（服务器权威数据的镜像，不含尚未发送的本地修改）。
    public internal(set) var snapshot: LedgerSnapshot
    /// 当前同步阶段。
    public internal(set) var phase: SyncPhase
    /// 写操作队列，按入队顺序。
    public internal(set) var pending: [PendingOperation]
    /// 上次成功拉取增量的时间。
    public internal(set) var lastSynced: Date?
    /// 所属账户；预览模型为 nil。
    public let account: AccountInfo?

    /// 预览 / 测试用：不连服务器，只展示给定副本。`refresh` 等方法什么也不做。
    public init(preview snapshot: LedgerSnapshot, pending: [PendingOperation] = [], phase: SyncPhase = .idle) {
        self.snapshot = snapshot
        self.pending = pending
        self.phase = phase
        self.account = nil
    }

    /// 按顺序发送队列中处于 `.waiting` 的项，然后拉取增量。可重复调用，同一时间只跑一轮。
    public func refresh() async {}

    /// 写操作入队：先持久化，再触发一次 `refresh()`。`path` 不在可幂等写接口表里时抛错。
    public func enqueue(path: String, body: Data, summary: String) async throws {}

    /// 把一项 `.needsAttention` 改回 `.waiting` 并立即尝试发送（标识与正文不变）。
    public func retry(_ id: PendingOperation.ID) async {}

    /// 从队列移除一项（用户确认放弃）。
    public func discard(_ id: PendingOperation.ID) async {}
}
