// 移植 web/src/forms/RecordForm.tsx 新增路径，向界面发布录入状态和保存缺项。
import Foundation
import Observation
import ObiCore

/// 条码与当前绑定发行版的核对状态。
public enum EntryVerification: String, Sendable {
    /// 当前没有未核对的条码改动。
    case verified
    /// 等待扫描结果或复核旧身份。
    case pending
    /// 条码仍未核对。
    case failed
}

/// 确认发行版后仍需显示的实物问题。
public struct EntryAsk: Equatable, Sendable {
    /// 需要确认实物介质。
    public let medium: Bool
    /// 需要确认实物地区。
    public let region: Bool
}

/// 一次新增副本的录入会话，所有可观察状态从主 actor 更新。
@MainActor @Observable
public final class RecordEntryModel {
    /// 当前草稿，通过模型方法修改。
    public internal(set) var draft: RecordDraft
    /// 录入所用模块开关。
    public let modules: EntryModules
    /// 发行版查询状态。
    public internal(set) var flow = FLOW_START
    /// 当前查询方式。
    public internal(set) var mode: QueryKind = .barcode
    /// 当前查询介质。
    public internal(set) var lookupMedium: LookupMedium = .auto
    /// 输入或扫描得到的条码。
    public internal(set) var barcode = ""
    /// 输入的唱片编号。
    public internal(set) var catalogNumber = ""
    /// 已合并去重的候选。
    public internal(set) var candidates: [ReleaseCandidate] = []
    /// 正在读取发行资料或核对旧绑定。
    public internal(set) var busy = false
    /// 发行资料读取提示。
    public internal(set) var message = ""
    /// 条码和当前发行身份的核对状态。
    public internal(set) var verification: EntryVerification = .verified
    /// 已绑定发行版仍需确认的问题。
    public internal(set) var ask = EntryAsk(medium: false, region: false)
    /// 封面匹配结果提示。
    public internal(set) var coverStatus = ""
    /// 是否还在匹配封面。
    public internal(set) var coverBusy = false
    /// 资料库返回的已选发行版网页，供已确认摘要打开。
    public var selectedReleaseURL: URL? {
        guard selectedRelease?.id == identityOf(draft.releaseInfo), let selectedRelease,
              let url = URL(string: selectedRelease.url), url.scheme == "https", url.host != nil
        else { return nil }
        return url
    }
    /// 最近一次查询里各资料库的结果。
    public internal(set) var sourceStates = JSONValue.emptyObject
    /// 正在单独重试的资料库。
    public internal(set) var retryingSource = ""
    /// 选定版本前的那批结果。
    public internal(set) var previous: PreviousResults?
    /// 版本自带的图都没拿到时加一，界面据此自动查找封面。
    public internal(set) var coverWanted = 0
    @ObservationIgnored private var coverTaken = 0
    /// 每次请求只自动查一次（表单行滚出视口会重建）。
    public func takeCoverRequest() -> Bool {
        guard coverWanted > coverTaken else { return false }
        coverTaken = coverWanted
        return draft.cover?.isEmpty ?? true
    }
    /// 照片槽及处理状态。
    public internal(set) var photos: [EntryPhoto] = []
    /// 最近的照片数量提示。
    public internal(set) var notice = ""

    public internal(set) var originalRecord: Record?

    @ObservationIgnored let catalog: CatalogService
    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored private let offlineCheck: @MainActor () -> Bool
    @ObservationIgnored var sequence = 0
    @ObservationIgnored var searching: SearchWork?
    @ObservationIgnored var selection: Task<Void, Never>?
    @ObservationIgnored var recheck: Task<Void, Never>?
    @ObservationIgnored var retryDelays = RETRY_DELAYS.map { Duration.milliseconds($0) }
    @ObservationIgnored var verifiedID = ""
    @ObservationIgnored var keptIdentity = JSONValue.emptyObject
    @ObservationIgnored var searchedBarcode = ""
    @ObservationIgnored var lastQuery: (kind: QueryKind, value: String)?
    @ObservationIgnored var queried: (kind: QueryKind, value: String)?
    /// 当前封面是程序配的：改选版本时跟着换，用户点选或上传的保留。
    @ObservationIgnored var coverAuto = false
    var selectedRelease: ReleaseCandidate?
    @ObservationIgnored var photoJobs: [(UUID, Data)] = []
    @ObservationIgnored var failedPhotoInputs: [UUID: Data] = [:]
    @ObservationIgnored var activePhotoJobs = 0

    /// 创建新表单，可注入离线状态、偏好存储及当前日期。
    public init(catalog: CatalogService, modules: EntryModules, defaults: UserDefaults = .standard,
                now: Date = Date(), isOffline: (@MainActor () -> Bool)? = nil) {
        self.catalog = catalog
        self.modules = modules
        self.defaults = defaults
        draft = RecordDraft(modules: modules, defaults: defaults, now: now)
        if let isOffline { offlineCheck = isOffline }
        else {
            let reachability = EntryReachability()
            offlineCheck = { reachability.offline }
        }
    }

    /// 没有连接服务器，查不了资料库，一开始就按断网录入。
    public var withoutCatalog = false
    /// 查不了资料库：设备离线，或没有连接服务器。
    public var isOffline: Bool { withoutCatalog || offlineCheck() }
    /// 设备本身没有网络，汇率也取不到。
    public var networkOffline: Bool { offlineCheck() }
    /// 当前副本的手动录入类型。
    public var entryKind: EntryKind? { entryKindOf(draft.releaseInfo) }
    /// 适用于当前候选列表的同版分组。
    public var candidateGroup: [ReleaseCandidate] { indistinctGroup(candidates) }
    /// 发行版卡片阶段。
    public var phase: Phase { flowPhase(flow, draft.releaseInfo) }
    /// 发行版卡片状态行。
    public var statusText: String {
        let text = flowStatus(flow, offline: isOffline)
        return withoutCatalog && text == flowStatus(Flow(), offline: true) ? "没有连接服务器，查不了资料库，请按实物手动录入" : text
    }
    /// 当前可否进入手动录入。
    public var manualOffered: Bool { ObiEntry.manualOffered(flow, offline: isOffline) }
    /// 是否只允许「待核对」类型。
    public var lockPending: Bool {
        entryKind != nil && (!identityOf(draft.releaseInfo).isEmpty
            || (originalRecord == nil && (flow.attempts < MANUAL_AFTER || isOffline)))
    }
    /// 是否显示专辑名 / 艺人输入。
    public var showCredits: Bool {
        let info = draft.releaseInfo
        return entryKind != nil || !info.text("ndlBibId").isEmpty
            || (releaseSettled(info) && (draft.title.trimmed.isEmpty || draft.artist.trimmed.isEmpty))
    }
    /// 实物确认卡是否展开。
    public var showCopyCard: Bool { releaseSettled(draft.releaseInfo) }
    /// 是否显示实物介质输入。
    public var showMedium: Bool { entryKind != nil || ask.medium }
    /// 是否显示实物地区输入。
    public var showRegion: Bool { entryKind != nil || ask.region }
    /// 当前实物介质。
    public var physicalMedium: Medium? { reportedMedium(draft.releaseInfo) }
    /// 当前实物地区。
    public var physicalRegion: String { copyRegion(draft.releaseInfo) }
    /// 当前版次说明。
    public var edition: String { draft.releaseInfo.text("edition") }
    /// 已确认的实物包装。
    public var physicalPackaging: String { reviewedPackaging(draft) }
    /// 当前侧标值，包含外版缺省值。
    public var effectiveObi: String { copyObi(draft.obi, draft.releaseInfo) }
    /// 可能是日版，需要明确选择侧标。
    public var requiresExplicitObi: Bool { maybeJapan(draft.releaseInfo) }

    /// 保存前还缺的字段及需要等待的工作。
    public var needs: [EntryNeed] {
        var required = newRecordNeeds(draft, modules: modules)
        let unverified = verification != .verified || barcode != draft.releaseInfo.text("barcode")
        if unverified && !required.contains(.release) { required.insert(.release, at: 0) }
        if busy { required.append(.reading) }
        if coverBusy { required.append(.cover) }
        if photos.contains(where: { $0.state == .processing }) { required.append(.photos) }
        return required
    }

    /// 所有缺项已补齐，且压缩和网络工作已完成。
    public var canSave: Bool { needs.isEmpty }

    /// 核对缺项，准备可直接交给 LedgerModel.enqueue 的稳定请求。
    public func save() throws -> (path: String, body: Data, summary: String) {
        let missing = needs
        if !missing.isEmpty { throw RecordEntryError.incomplete(missing) }
        let body = try RecordPayload.newRecord(draft: draft, photos: photos, modules: modules)
        if modules.acquisition {
            defaults.set(draft.location, forKey: EntryPreferences.location)
            defaults.set(draft.currency.rawValue, forKey: EntryPreferences.currency)
        }
        return ("/api/records", body, "新增 · " + draft.title)
    }
}
