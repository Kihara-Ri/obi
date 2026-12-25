// 页面按表观察同步结果。保留完整快照用于持久化与需要一致读取多张表的业务。
import ObiCore
import Observation

@MainActor @Observable
public final class LedgerTables {
    public private(set) var records: [JSONValue] = []
    public private(set) var sales: [JSONValue] = []
    public private(set) var shipments: [JSONValue] = []
    public private(set) var settings: JSONValue = .object([])
    public private(set) var modules: JSONValue?
    public private(set) var audit: [JSONValue] = []

    // 首次查询才构建。调整记录顺序时也要更新索引，保留按顺序查到的第一条。
    @ObservationIgnored private var exact: [[UInt8]: Int]?
    @ObservationIgnored private var byName: [String: Int]?
    @ObservationIgnored private var mapped: [Record]?

    init(_ snapshot: LedgerSnapshot) { update(snapshot) }

    func update(_ snapshot: LedgerSnapshot) {
        if records != snapshot.records {
            exact = nil
            byName = nil
            mapped = nil
            records = snapshot.records
        }
        if sales != snapshot.sales { sales = snapshot.sales }
        if shipments != snapshot.shipments { shipments = snapshot.shipments }
        if settings != snapshot.settings { settings = snapshot.settings }
        if modules != snapshot.modules { modules = snapshot.modules }
        if audit != snapshot.audit { audit = snapshot.audit }
    }

    /// 按服务器原顺序返回副本，保留缺少 ID 的旧数据。
    public var copies: [Record] {
        let rows = records
        if let mapped { return mapped }
        let result = rows.map(Record.init)
        mapped = result
        return result
    }

    /// 同步和导航标识按原始 UTF-8 字节匹配。
    public func record(bytes: [UInt8]) -> JSONValue? {
        let rows = records
        if exact == nil { exact = Self.index(rows) { Array($0.utf8) } }
        return exact?[bytes].map { rows[$0] }
    }

    /// 委托沿用 Swift 字符串的规范等价比较。
    public func firstCopy(matching id: String) -> Record? {
        let rows = records
        if byName == nil { byName = Self.index(rows) { $0 } }
        return byName?[id].map { Record(rows[$0]) }
    }

    private static func index<Key: Hashable>(_ rows: [JSONValue], key: (String) -> Key) -> [Key: Int] {
        var result: [Key: Int] = [:]
        for (offset, row) in rows.enumerated() {
            guard let id = row["id"]?.stringValue else { continue }
            let value = key(id)
            if result[value] == nil { result[value] = offset }
        }
        return result
    }
}
