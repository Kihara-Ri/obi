// 账本只读副本与原子增量拼装，无文件或网络操作。

/// 本地账本副本。三张表保留服务器行序与各行原始 JSON。
public struct LedgerSnapshot: Codable, Equatable, Sendable {
    // Swift 字符串比较会归并 Unicode 等价形式，服务端 ID 按原始字符区分。
    private typealias RowID = [UInt8]

    /// 有序副本行。
    public private(set) var records: [JSONValue] = []
    /// 有序销售行。
    public private(set) var sales: [JSONValue] = []
    /// 有序运输行。
    public private(set) var shipments: [JSONValue] = []
    /// 最新设置。
    public private(set) var settings: JSONValue = .object([])
    /// 最新模块配置。
    public private(set) var modules: JSONValue?
    /// 最新近期操作。
    public private(set) var audit: [JSONValue] = []
    /// 最新汇率服务状态。
    public private(set) var rateService: JSONValue?
    /// 最新实例状态。
    public private(set) var service: JSONValue?
    /// 上次成功应用的原样游标，初次同步前为 nil。
    public private(set) var cursor: String?

    /// 创建尚未同步的空副本。
    public init() {}

    /// 按表读取有序原始行。
    public func rows(in table: LedgerTable) -> [JSONValue] {
        switch table {
        case .records: records
        case .sales: sales
        case .shipments: shipments
        }
    }

    /// 原子应用同步响应。行 ID 或完整顺序无效时抛错，所有字段及游标维持原值。
    public mutating func apply(_ changes: SyncChanges) throws {
        let records = try updatedRows(in: .records, changes: changes)
        let sales = try updatedRows(in: .sales, changes: changes)
        let shipments = try updatedRows(in: .shipments, changes: changes)

        self.records = records
        self.sales = sales
        self.shipments = shipments
        settings = changes.settings
        modules = changes.modules
        audit = changes.audit
        rateService = changes.rateService
        service = changes.service
        cursor = changes.cursor
    }

    private func updatedRows(in table: LedgerTable, changes: SyncChanges) throws -> [JSONValue] {
        let incoming = changes.put[table, default: []]
        let incomingIDs = try Self.checkedIDs(incoming, table: table)
        if changes.reset { return incoming }

        let previous = rows(in: table)
        let previousIDs = try Self.checkedIDs(previous, table: table)
        let dropped = changes.drop[table, default: []].map { RowID($0.utf8) }
        let removed = Set(dropped).union(incomingIDs)
        let kept = zip(previousIDs, previous).filter { !removed.contains($0.0) }
        guard let order = changes.order[table] else { return kept.map(\.1) + incoming }

        var byID = Dictionary(uniqueKeysWithValues: kept)
        for (id, row) in zip(incomingIDs, incoming) {
            byID[id] = row
        }
        let ordered = try order.map { id in
            guard let row = byID.removeValue(forKey: RowID(id.utf8)) else {
                throw LedgerSyncError.unknownOrRepeatedOrderID(table: table, id: id)
            }
            return row
        }
        guard byID.isEmpty else { throw LedgerSyncError.incompleteOrder(table: table) }
        return ordered
    }

    private static func checkedIDs(_ rows: [JSONValue], table: LedgerTable) throws -> [RowID] {
        var seen: Set<RowID> = []
        return try rows.enumerated().map { index, row in
            guard let id = row["id"]?.stringValue, !id.isEmpty else {
                throw LedgerSyncError.invalidRowID(table: table, index: index)
            }
            let key = RowID(id.utf8)
            guard seen.insert(key).inserted else {
                throw LedgerSyncError.duplicateRowID(table: table, id: id)
            }
            return key
        }
    }
}

/// 无法可靠拼装时的错误，调用方可不带游标重拉。
public enum LedgerSyncError: Error, Equatable, Sendable {
    /// 原有或新返回的行缺少非空字符串 ID。索引相对当前校验的行数组。
    case invalidRowID(table: LedgerTable, index: Int)
    /// 原有行列表或 put 列表内出现重复 ID。
    case duplicateRowID(table: LedgerTable, id: String)
    /// 顺序数组引用了不存在的 ID 或重复引用同一行。
    case unknownOrRepeatedOrderID(table: LedgerTable, id: String)
    /// 顺序数组遗漏了拼装后的行。
    case incompleteOrder(table: LedgerTable)
}
