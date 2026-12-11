// 解码持久增量接口的信封，同时保留每张表的派生原始行。
import Foundation

/// 持久增量接口同步的表。
public enum LedgerTable: String, CaseIterable, Codable, Sendable {
    /// 实物副本。
    case records
    /// 销售单。
    case sales
    /// 运输单。
    case shipments
}

/// 持久增量接口的信封与整份附属状态。
public struct SyncChanges: Equatable, Sendable {
    /// 成功应用后保存的原样游标。
    public let cursor: String
    /// 当前同步索引的世代。
    public let epoch: String
    /// 服务端增量版本。
    public let version: Int
    /// 是否以 put 全量替换本地表。
    public let reset: Bool
    /// 全量或新增、更新的整行，按服务器顺序。
    public let put: [LedgerTable: [JSONValue]]
    /// 从服务器状态消失的行 ID。
    public let drop: [LedgerTable: [String]]
    /// 需要重排的表与对应的完整 ID 顺序。
    public let order: [LedgerTable: [String]]
    /// 本次响应的完整设置。
    public let settings: JSONValue
    /// 本次响应的完整模块配置。
    public let modules: JSONValue
    /// 本次响应的完整近期审计列表。
    public let audit: [JSONValue]
    /// 本次响应的汇率服务状态。未启用时为 nil。
    public let rateService: JSONValue?
    /// 本次响应的完整实例状态。
    public let service: JSONValue

    /// 从接口的原始响应字节解码。
    public init(data: Data) throws {
        try self.init(json: JSONValue(data: data))
    }

    /// 从已保留键序的 JSON 解码同步信封。行 ID 与顺序表在应用时校验。
    public init(json: JSONValue) throws {
        cursor = try Self.require(json["cursor"]?.stringValue, "cursor")
        epoch = try Self.require(json["epoch"]?.stringValue, "epoch")
        version = try Self.require(json["version"]?.intValue, "version")
        reset = try Self.require(json["reset"]?.boolValue, "reset")
        settings = try Self.require(json["settings"]?.objectValue, "settings")
        modules = try Self.require(json["modules"]?.objectValue, "modules")
        audit = try Self.require(json["audit"]?.arrayValues, "audit")
        service = try Self.require(json["service"]?.objectValue, "service")

        if let rate = json["rateService"] {
            rateService = try Self.require(rate.objectValue, "rateService")
        } else {
            rateService = nil
        }

        let putObject = try Self.require(json["put"]?.objectValue, "put")
        let dropObject = try Self.require(json["drop"]?.objectValue, "drop")
        let orderObject = json["order"]
        if let orderObject, orderObject.objectMembers == nil {
            throw SyncChangesError.invalidField("order")
        }

        var put: [LedgerTable: [JSONValue]] = [:]
        var drop: [LedgerTable: [String]] = [:]
        var order: [LedgerTable: [String]] = [:]
        for table in LedgerTable.allCases {
            let name = table.rawValue
            put[table] = try Self.require(putObject[name]?.arrayValues, "put.\(name)")
            drop[table] = try Self.readIDs(dropObject[name], "drop.\(name)")
            if let ids = orderObject?[name] {
                order[table] = try Self.readIDs(ids, "order.\(name)")
            }
        }
        self.put = put
        self.drop = drop
        self.order = order
    }

    private static func require<Value>(_ value: Value?, _ path: String) throws -> Value {
        guard let value else { throw SyncChangesError.invalidField(path) }
        return value
    }

    private static func readIDs(_ json: JSONValue?, _ path: String) throws -> [String] {
        let values = try require(json?.arrayValues, path)
        return try values.map { try require($0.stringValue, path) }
    }
}

/// 同步信封缺少必需字段或字段的类型不符合契约。
public enum SyncChangesError: Error, Equatable, Sendable {
    /// 缺失或无效字段的路径。
    case invalidField(String)
}
