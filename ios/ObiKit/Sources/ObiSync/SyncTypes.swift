// ObiSync 对外的值类型：写操作队列项、同步阶段、账户信息。App 界面只依赖这里和 LedgerModel。
import Foundation
import ObiCore
import ObiLocal
import ObiNetwork

/// 写操作队列里的一项。发出前就分配好操作标识，重发时路径、正文字节、标识都不变（D-066）。
public struct PendingOperation: Codable, Identifiable, Equatable, Sendable {
    /// 操作标识，同时作为请求头 `Idempotency-Key`。
    public let id: UUID
    /// 服务器接口路径，必须是支持操作标识的写接口（如 `/api/records`）。
    public let path: String
    /// 原样保存的请求体字节。
    public let body: Data
    /// 给人看的一句话，例如「新增 · Wish You Were Here」。
    public let summary: String
    /// 入队时间。
    public let createdAt: Date
    /// 当前处理状态。
    public var state: PendingState
    /// 该时间之前绝不发送。旧队列和已开始投递的请求没有此标记。
    public internal(set) var undoUntil: Date?
    /// 用户从委托条目发起入库时，由同一份待发文件持久化关联请求。
    public let reservationLink: PendingReservationLink?
    /// 离线期间按手机上的版本号写成的操作，发送前要换成服务器当前的版本号（D-074）。
    var rebase: PendingRebase?
    private var parsed = ParsedBody()

    /// 落盘的字段；`parsed` 只在内存里。
    private enum CodingKeys: String, CodingKey {
        case id, path, body, summary, createdAt, state, undoUntil, reservationLink, rebase
    }

    /// 解析好的请求正文，图片内容缩为 `data:`。发送仍用原始 `body`。
    public var fields: JSONValue? { parsed.fields(of: body) }

    /// 创建一项新的待发送操作。
    public init(id: UUID = UUID(), path: String, body: Data, summary: String,
                createdAt: Date = Date(), state: PendingState = .waiting,
                reservationLink: PendingReservationLink? = nil) {
        self.id = id
        self.path = path
        self.body = body
        self.summary = summary
        self.createdAt = createdAt
        self.state = state
        self.reservationLink = reservationLink
    }
}

/// 一次本机写入的短时反馈。不是同步成功回执；队列很快清空也不丢失提示。
/// 不写盘、不在重新登录/重启时重放。仍可撤销的请求才有撤销截止时间。
public struct LedgerWriteNotice: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let summary: String
    public let path: String
    public let expiresAt: Date
    public let undoUntil: Date?
    /// 请求正文里提到的副本、销售单编号和封面路径，界面按它们找封面；找不到就用图标。
    public let refs: [String]
    /// 售出或上架表单离场后再显示反馈，其他记录及时显示。
    public let presentationDelay: Duration

    public init(id: UUID = UUID(), summary: String, path: String, savedAt: Date = .now, undoUntil: Date? = nil,
                body: Data = Data()) {
        refs = Self.refs(in: body)
        let isListing = path == "/api/listing/details"
            && (try? JSONValue(data: body))?["mode"]?.stringValue == "list"
        let leavesDetail = path == "/api/sales" || path == "/api/sales/bundle" || isListing
        presentationDelay = leavesDetail ? .milliseconds(650) : .milliseconds(120)
        self.id = id
        self.summary = summary
        self.path = path
        self.undoUntil = undoUntil
        expiresAt = undoUntil ?? savedAt.addingTimeInterval(5)
    }

    public static func refs(in body: Data) -> [String] {
        guard let json = try? JSONValue(data: body) else { return [] }
        let rows = [json] + (json["items"]?.arrayValues ?? []) + (json["entries"]?.arrayValues ?? [])
        var out = rows.flatMap { row in ["id", "recordId", "saleId", "cover"].compactMap { row[$0]?.stringValue } }
        for key in ["ids", "recordIds"] { out += json[key]?.arrayValues?.compactMap(\.stringValue) ?? [] }
        var seen = Set<String>()
        return out.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

}

/// 版本号改写的进度。改写后先落盘再发送，断线重发时正文不变。
enum PendingRebase: Codable, Equatable, Sendable {
    case needed, done
}

/// 队列项的状态。
public enum PendingState: Codable, Equatable, Sendable {
    /// 等待发送：包括还没发、或因断网 / 超时 / 5xx 等可重试原因暂停。
    case waiting
    /// 服务器明确拒绝（400 校验失败、409 冲突、422 标识冲突等），需要用户查看后重试或放弃；
    /// 后面的操作照常发送，不被它卡住。
    case needsAttention(status: Int?, message: String)
    /// 服务器确认入库，却只返回了占位回执。用户需在委托里选回副本。
    case missingRecordID
    /// 副本已入库，用户需要确认是否是某项委托／想要的专辑。
    case awaitingReservationMatch(String)

    public var recordAlreadySaved: Bool {
        switch self {
        case .missingRecordID, .awaitingReservationMatch: true
        default: false
        }
    }
}

/// 整体同步阶段，供界面显示状态条。
public enum SyncPhase: Equatable, Sendable {
    /// 空闲，本地副本是上次成功同步的结果。
    case idle
    /// 正在发送队列或拉取增量。
    case syncing
    /// 连不上服务器；本地副本可照常浏览，写操作进队列。
    case offline
    /// 授权失效（续期被拒或单次授权到期），需要重新登录；队列保留不丢。
    case needsLogin
    /// 其它失败（服务器 5xx、响应无法解析等），附给人看的说明。
    case failed(message: String)
}

/// 已登录的服务器账户，持久化在 App 的数据目录里（令牌本身在钥匙串）。
public struct AccountInfo: Codable, Equatable, Sendable {
    /// 服务器 origin，例如 `https://obi.example.com`。
    public let origin: URL
    /// 动态注册得到的客户端标识。
    public let clientID: String
    /// 登录时间。
    public let signedInAt: Date

    /// 创建账户记录。
    public init(origin: URL, clientID: String, signedInAt: Date) {
        self.origin = origin
        self.clientID = clientID
        self.signedInAt = signedInAt
    }

    /// 账本只存在这台手机上，没有连接服务器。
    public var isLocal: Bool { origin == LocalLedger.origin }

    static func local() -> AccountInfo { AccountInfo(origin: LocalLedger.origin, clientID: "local", signedInAt: Date()) }
}

/// 登录过程中给用户看的错误。
public enum SignInError: LocalizedError, Equatable, Sendable {
    /// 用户在登录页取消。
    case cancelled
    /// 服务器返回拒绝（所有者点了拒绝）。
    case denied
    /// 其它原因，附说明。
    case failed(String)

    /// 给人看的说明。
    public var errorDescription: String? {
        switch self {
        case .cancelled: "已取消登录"
        case .denied: "服务器拒绝了这次授权"
        case .failed(let message): message
        }
    }
}
