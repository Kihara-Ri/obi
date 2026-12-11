// 移植 web/src/core/release-flow.ts 的纯状态机及状态行原文。
import ObiCore

/// 发行版查询方式。
public enum QueryKind: String, CaseIterable, Sendable {
    /// 按条码。
    case barcode
    /// 按唱片编号。
    case catalog
}

/// 手动录入类型。
public enum EntryKind: String, CaseIterable, Sendable {
    /// 待核对。
    case pending
    /// 资料库未收录的正式版。
    case manual
    /// 非官方发行。
    case unofficial

    /// 类型显示名。
    public var label: String {
        switch self {
        case .pending: "待核对"
        case .manual: "未收录的正式版"
        case .unofficial: "非官方发行"
        }
    }

    /// 类型的用途说明。
    public var hint: String {
        switch self {
        case .pending: "先入库，之后再找到对应的发行版"
        case .manual: "资料库没有这一版，按实物填写"
        case .unofficial: "私版 / Bootleg，版本说明里写明来源"
        }
    }
}

/// 查询结果的状态机输入。
public enum Outcome: Equatable, Sendable {
    /// 有结果，按实际显示卡片计数。
    case found(count: Int, note: String, lead: String)
    /// 可用资料库都没有匹配。
    case none(note: String)
    /// 来源暂不可用。
    case unavailable(note: String)
    /// 查询输入或请求校验有误。
    case invalid(message: String)
}

/// 最近一次查询的状态。
public enum LookupState: Equatable, Sendable {
    /// 等待输入。
    case idle
    /// 查询或退避重试。
    case searching(kind: QueryKind, retry: Int)
    /// 等待选定发行版。
    case choosing(count: Int, note: String, lead: String)
    /// 查无结果。
    case missed(kind: QueryKind, note: String)
    /// 来源不可用。
    case unavailable(kind: QueryKind, note: String)
    /// 输入错误。
    case invalid(message: String)
}

/// 发行版卡片的展示阶段。
public enum Phase: String, Sendable {
    /// 待输入、查找中、选择中。
    case idle, searching, choosing
    /// 未搜到、资料库不可用、输入有误。
    case missed, unavailable, invalid
    /// 已绑定、手动录入。
    case bound, entry
}

/// 查询状态及累计未命中次数。
public struct Flow: Equatable, Sendable {
    /// 最近一次查询的状态。
    public internal(set) var state: LookupState = .idle
    /// 查无结果及不可用的次数。
    public internal(set) var attempts = 0
    /// 已发起查询的记录。
    public internal(set) var queries: [String] = []
}

/// 新表单的起始查询状态。
public let FLOW_START = Flow()
/// 来源暂不可用时的两次退避（毫秒）。
public let RETRY_DELAYS = [1500, 3000]
/// 开放手动录入的未命中次数。
public let MANUAL_AFTER = 2

/// 查询状态机事件。
public enum FlowEvent: Sendable {
    /// 启动查询。
    case start(kind: QueryKind, query: String)
    /// 开始退避重试。
    case retry(kind: QueryKind, retry: Int)
    /// 收到查询结果。
    case result(kind: QueryKind, outcome: Outcome)
    /// 收回查询状态，保留查询历史。
    case reset
}

/// 应用一个事件，失败校验不增加次数。
public func flowStep(_ flow: Flow, _ event: FlowEvent) -> Flow {
    var next = flow
    switch event {
    case .start(let kind, let query):
        next.state = .searching(kind: kind, retry: 0)
        next.queries.append(kind.rawValue + ":" + query)
    case .retry(let kind, let retry): next.state = .searching(kind: kind, retry: retry)
    case .reset: next.state = .idle
    case .result(let kind, let outcome):
        switch outcome {
        case .found(let count, let note, let lead) where count != 0:
            next.state = .choosing(count: count, note: note, lead: lead)
        case .found(_, let note, _), .none(let note):
            next.attempts += 1
            next.state = .missed(kind: kind, note: note)
        case .unavailable(let note):
            next.attempts += 1
            next.state = .unavailable(kind: kind, note: note)
        case .invalid(let message): next.state = .invalid(message: message)
        }
    }
    return next
}

/// 是否开放手动录入。
public func manualOffered(_ flow: Flow, offline: Bool) -> Bool { offline || flow.attempts >= MANUAL_AFTER }

/// 副本的手动类型，数字参考按待核对。
public func entryKindOf(_ info: JSONValue) -> EntryKind? {
    if info.text("unofficial") == "1" { return .unofficial }
    if info.text("pendingRelease") == "1" || (!identityOf(info).isEmpty && isDigitalReference(info)) { return .pending }
    return info.text("manualRelease") == "1" && identityOf(info).isEmpty ? .manual : nil
}

/// 各手动类型的持久化标记。
public func entryFlags(_ kind: EntryKind) -> JSONValue {
    textFields(["manualRelease": kind == .pending ? "" : "1", "pendingRelease": kind == .pending ? "1" : "",
                "unofficial": kind == .unofficial ? "1" : ""])
}

/// 查询和选版本优先，再判断手动录入或已绑定。
public func flowPhase(_ flow: Flow, _ info: JSONValue) -> Phase {
    switch flow.state {
    case .searching: return .searching
    case .choosing: return .choosing
    default: break
    }
    if entryKindOf(info) != nil { return .entry }
    if !identityOf(info).isEmpty { return .bound }
    switch flow.state {
    case .missed: return .missed
    case .unavailable: return .unavailable
    case .invalid: return .invalid
    default: return .idle
    }
}

/// 查询状态行文案。
public func flowStatus(_ flow: Flow, offline: Bool) -> String {
    let offlineText = "当前没有网络，可以先按待核对录入"
    switch flow.state {
    case .searching(_, let retry): return retry == 0 ? "" : "资料库没有答复，第 \(retry + 1) 次重试…"
    case .choosing(let count, let note, let lead):
        let result = lead == "digital" ? "仅找到 \(count) 条数字参考" : "\(lead) \(count) 个版本，请选择"
        return result + (note.isEmpty ? "" : " · \(note) 没连上")
    case .missed(let kind, _):
        if manualOffered(flow, offline: offline) {
            return kind == .barcode ? "条码还是查不到，可以手动录入" : "这个编号也查不到，可以手动录入"
        }
        return kind == .barcode ? "条码查不到，试试唱片编号（侧标或背面的编号，如 SRCL-1234）" : "这个编号查不到，核对一下再查一次"
    case .unavailable(_, let note):
        return offline ? offlineText : "资料库暂时不可用" + (note.isEmpty ? "" : "（\(note)）")
    case .invalid(let message): return message
    default: return offline ? offlineText : ""
    }
}
