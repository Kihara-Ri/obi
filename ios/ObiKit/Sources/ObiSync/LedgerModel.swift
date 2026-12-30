// App 界面观察的账本模型：本地副本、同步阶段、写操作队列。串行协调本地持久化和网络刷新。
import Foundation
import Observation
import ObiCore
import ObiLocal
import ObiNetwork

/// 一个已登录服务器的本地账本。界面只读它的属性、调用它的方法；所有状态改动在主线程发布。
///
/// - 启动时先从磁盘读出上次的副本和队列（离线也能立刻浏览），由 App 触发刷新。
/// - `refresh()`：先按顺序发送队列，再按游标拉增量并应用；失败按 `SyncPhase` 归类，不抛给界面。
/// - `enqueue`：写操作先落盘再尝试发送，返回时已持久化；断网时留在队列里。
@MainActor @Observable
public final class LedgerModel {
    /// 当前本地副本（服务器权威数据的镜像，不含尚未发送的本地修改）。
    public internal(set) var snapshot: LedgerSnapshot {
        didSet { tables.update(snapshot) }
    }
    public let tables: LedgerTables
    /// 当前同步阶段。
    public internal(set) var phase: SyncPhase
    /// 写操作队列，按入队顺序。
    public internal(set) var sendingID: UUID? { didSet { sentFraction = 0 } }
    /// 正在发送的那一项已传出的比例。
    public internal(set) var sentFraction = 0.0
    public internal(set) var pending: [PendingOperation]
    public internal(set) var lastWriteNotice: LedgerWriteNotice? // 最新本机持久化的业务操作，独立于同步队列生命周期。
    /// 上次成功拉取增量的时间。
    public internal(set) var lastSynced: Date?
    /// 所属账户；预览模型为 nil。
    public internal(set) var account: AccountInfo?
    /// 账本只存在这台手机上，没有连接服务器。
    public var isLocal: Bool { account?.isLocal == true }
    /// 还没并入服务器的离线操作数，不在合并时为 0。
    public internal(set) var mergeRemaining = 0
    /// 手机上有一份离线账本等着并入当前服务器。
    @ObservationIgnored var needsMerge = false
    /// 当前连接的共享 API 客户端，账本、资料库与图片共用同一续期提供者。
    public var apiClient: APIClient? { isSigningOut ? nil : connection?.api }
    /// 本次会话中已收到回执的新增副本，用于在增量到达时接续原列表行。
    public internal(set) var newRecordHandoffs: [NewRecordHandoff] = []

    /// 预览 / 测试用：不连服务器，只展示给定副本。`refresh` 等方法什么也不做。
    public init(preview snapshot: LedgerSnapshot, pending: [PendingOperation] = [], phase: SyncPhase = .idle) {
        tables = LedgerTables(snapshot)
        self.snapshot = snapshot
        self.pending = pending
        self.phase = phase
        self.account = nil
        self.disk = nil
    }

    @ObservationIgnored let disk: LedgerDisk?
    private(set) var connection: LedgerConnection?
    @ObservationIgnored private var outboxFailure: String?
    @ObservationIgnored var appliedQueueRevision = 0
    /// 同一时刻只由一个已呈现的页面领取某张副本的匹配提示。
    @ObservationIgnored var presentedRecordMatches: Set<UUID> = []
    @ObservationIgnored private(set) var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var refreshAgain = false
    @ObservationIgnored private var recheckAuthorization = false
    @ObservationIgnored private var rateRefreshRequested = false
    @ObservationIgnored private var pullingRates = false
    @ObservationIgnored lazy var ratePreparation = LedgerRatePreparation(ledger: self)
    @ObservationIgnored private(set) var suspended = false
    private(set) var isSigningOut = false
    @ObservationIgnored var requiresFullPull = false
    @ObservationIgnored var validator: PullValidator?
    /// 离线验收副本有独立的磁盘队列，不创建服务器连接。
    public var isLocalSample: Bool { disk != nil && connection == nil && !isSigningOut }

    init(_ local: StoredLedger, disk: LedgerDisk, connection: LedgerConnection?) {
        account = connection == nil ? nil : local.account
        tables = LedgerTables(local.snapshot)
        snapshot = local.snapshot
        lastSynced = local.lastSynced
        pending = local.pending
        phase = local.outboxFailure.map { .failed(message: $0) } ?? (connection == nil ? .offline : .idle)
        self.disk = disk
        self.connection = connection
        outboxFailure = local.outboxFailure
        requiresFullPull = local.requiresFullPull
        needsMerge = local.needsMerge
        connection?.authorization.ledger = self
    }
    /// 按顺序发送队列中处于 `.waiting` 的项，然后拉取增量。可重复调用，同一时间只跑一轮。
    public func refresh() async {
        if refreshTask == nil { startRefresh() }
        else if pullingRates { refreshAgain = true }
        await refreshTask?.value
    }

    func scheduleRefresh() {
        if refreshTask == nil {
            startRefresh()
        } else {
            refreshAgain = true
        }
    }

    func refreshAfterAuthorizationFailure(from client: APIClient) {
        guard apiClient === client, !suspended, phase != .needsLogin else { return }
        if outboxFailure != nil {
            // 队列损坏时不运行同步，已由共享客户端确认的授权错误仍可重新登录。
            phase = failurePhase(for: APIError.requiresLogin)
            return
        }
        // 用正常同步错误分类更新状态。若错误来自同步请求自身，由当前这一轮处理。
        recheckAuthorization = true
        scheduleRefresh()
    }

    func scheduleRateRefresh() {
        guard ratePreparation.isActive, !suspended, !isSigningOut, phase != .needsLogin else { return }
        rateRefreshRequested = true
        if refreshTask == nil { startRefresh(ratesOnly: true) }
    }

    private func startRefresh(ratesOnly: Bool = false) {
        guard let disk, let connection, !suspended, !isSigningOut,
              outboxFailure == nil else { return }
        refreshAgain = false
        pullingRates = ratesOnly
        refreshTask = Task {
            defer {
                refreshTask = nil
                if rateRefreshRequested { scheduleRateRefresh() }
            }
            if ratesOnly {
                rateRefreshRequested = false
                if ratePreparation.isActive, !suspended, phase != .needsLogin {
                    await runRateRefresh(disk: disk, connection: connection)
                }
                pullingRates = false
                guard !suspended, !isSigningOut, refreshAgain || recheckAuthorization else { return }
            }
            var checkedAuthorization = false
            repeat {
                refreshAgain = false
                checkedAuthorization = checkedAuthorization || recheckAuthorization
                recheckAuthorization = false
                phase = .syncing
                await runRefresh(disk: disk, connection: connection)
            } while !suspended && !isSigningOut && (
                (refreshAgain && phase == .idle) ||
                (recheckAuthorization && !checkedAuthorization && phase != .needsLogin)
            )
        }
    }

    func suspendRefresh(closing: Bool = false) async {
        suspended = true
        isSigningOut = closing
        rateRefreshRequested = false
        ratePreparation.cancel(reset: true)
        await refreshTask?.value
        await connection?.api.suspendAuthorization()
    }

    /// 留下本机副本时先停住同步，授权仍可用来下载图片。
    func pauseRefresh() async {
        suspended = true
        rateRefreshRequested = false
        ratePreparation.cancel(reset: true)
        await refreshTask?.value
    }

    func resume(with connection: LedgerConnection, full: Bool = false) {
        self.connection = connection
        connection.authorization.ledger = self
        suspended = false
        requiresFullPull = requiresFullPull || full
        phase = outboxFailure.map { .failed(message: $0) } ?? .idle
        scheduleRefresh()
    }

    func finishSignOut() {
        connection = nil
        snapshot = LedgerSnapshot()
        pending = []
        lastWriteNotice = nil
        newRecordHandoffs = []
        lastSynced = nil
        needsMerge = false
        mergeRemaining = 0
        phase = .needsLogin
        // 已发出的磁盘操作可能还有未恢复的主线程续体。
        appliedQueueRevision = .max
    }

    /// 前后台切换时启停汇率准备与重试，账本写队列仍由原同步流程管理。
    public func setRatePreparationActive(_ active: Bool) {
        ratePreparation.isActive = active
        if !active {
            rateRefreshRequested = false
            ratePreparation.cancel()
        }
    }
}
