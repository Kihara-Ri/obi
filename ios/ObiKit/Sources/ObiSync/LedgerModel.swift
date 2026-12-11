// App 界面观察的账本模型：本地副本、同步阶段、写操作队列。串行协调本地持久化和网络刷新。
import Foundation
import Observation
import ObiCore
import ObiNetwork

/// 一个已登录服务器的本地账本。界面只读它的属性、调用它的方法；所有状态改动在主线程发布。
///
/// - 启动时先从磁盘读出上次的副本和队列（离线也能立刻浏览），由 App 触发刷新。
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
    public internal(set) var account: AccountInfo?

    /// 预览 / 测试用：不连服务器，只展示给定副本。`refresh` 等方法什么也不做。
    public init(preview snapshot: LedgerSnapshot, pending: [PendingOperation] = [], phase: SyncPhase = .idle) {
        self.snapshot = snapshot
        self.pending = pending
        self.phase = phase
        self.account = nil
        self.disk = nil
    }

    @ObservationIgnored let disk: LedgerDisk?
    @ObservationIgnored private(set) var connection: LedgerConnection?
    @ObservationIgnored private var outboxFailure: String?
    @ObservationIgnored private var appliedQueueRevision = 0
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var refreshAgain = false
    @ObservationIgnored private(set) var suspended = false
    @ObservationIgnored private(set) var isSigningOut = false
    @ObservationIgnored var requiresFullPull = false
    @ObservationIgnored var validator: PullValidator?

    init(_ local: StoredLedger, disk: LedgerDisk, connection: LedgerConnection) {
        account = local.account
        snapshot = local.snapshot
        lastSynced = local.lastSynced
        pending = local.pending
        phase = local.outboxFailure.map { .failed(message: $0) } ?? .idle
        self.disk = disk
        self.connection = connection
        outboxFailure = local.outboxFailure
        requiresFullPull = local.requiresFullPull
    }

    /// 按顺序发送队列中处于 `.waiting` 的项，然后拉取增量。可重复调用，同一时间只跑一轮。
    public func refresh() async {
        if refreshTask == nil { startRefresh() }
        await refreshTask?.value
    }

    /// 写操作入队：先持久化，再触发一次 `refresh()`。`path` 不在可幂等写接口表里时抛错。
    public func enqueue(path: String, body: Data, summary: String) async throws {
        guard disk != nil else { return }
        guard IdempotentWrites.supported.contains(path) else { throw APIError.invalidAPIPath }
        guard !isSigningOut else { throw APIError.requiresLogin }
        let entry = PendingOperation(path: path, body: body, summary: summary)
        do {
            try await updateQueue { $0.append(entry) }
        } catch {
            phase = failurePhase(for: error)
            throw error
        }
        scheduleRefresh()
    }

    /// 把一项 `.needsAttention` 改回 `.waiting` 并立即尝试发送（标识与正文不变）。
    public func retry(_ id: PendingOperation.ID) async {
        guard disk != nil, !isSigningOut else { return }
        do {
            try await updateQueue { items in
                if let index = items.firstIndex(where: { $0.id == id }),
                   case .needsAttention = items[index].state {
                    items[index].state = .waiting
                }
            }
            scheduleRefresh()
            await refreshTask?.value
        } catch {
            phase = failurePhase(for: error)
        }
    }

    /// 从队列移除一项（用户确认放弃）。
    public func discard(_ id: PendingOperation.ID) async {
        guard disk != nil, !isSigningOut else { return }
        do {
            try await updateQueue { $0.removeAll { $0.id == id } }
        } catch {
            phase = failurePhase(for: error)
        }
    }

    func updateQueue(_ edit: @Sendable (inout [PendingOperation]) -> Void) async throws {
        guard let disk else { return }
        let update = try await disk.editQueue(edit)
        // 两次磁盘操作的主线程续体可能逆序恢复。
        if update.revision > appliedQueueRevision {
            appliedQueueRevision = update.revision
            pending = update.items
        }
    }

    func scheduleRefresh() {
        if refreshTask == nil {
            startRefresh()
        } else {
            refreshAgain = true
        }
    }

    private func startRefresh() {
        guard let disk, let connection, !suspended, !isSigningOut, outboxFailure == nil else { return }
        refreshTask = Task {
            defer { refreshTask = nil }
            repeat {
                refreshAgain = false
                phase = .syncing
                await runRefresh(disk: disk, connection: connection)
            } while refreshAgain && phase == .idle && !suspended && !isSigningOut
        }
    }

    func suspendRefresh(closing: Bool = false) async {
        suspended = true
        isSigningOut = closing
        await refreshTask?.value
    }

    func resume(with connection: LedgerConnection, full: Bool = false) {
        self.connection = connection
        suspended = false
        requiresFullPull = requiresFullPull || full
        phase = outboxFailure.map { .failed(message: $0) } ?? .idle
        scheduleRefresh()
    }

    func finishSignOut() {
        connection = nil
        snapshot = LedgerSnapshot()
        pending = []
        lastSynced = nil
        phase = .needsLogin
        // 已发出的磁盘操作可能还有未恢复的主线程续体。
        appliedQueueRevision = .max
    }
}
