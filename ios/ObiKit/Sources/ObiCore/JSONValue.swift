// 保存服务器 JSON 的字段顺序和数字原文，供账本副本与类型化视图共用。
import Foundation

/// JSON 对象的一组键值，按数组中的位置保存。
public struct JSONMember: Equatable, Sendable {
    /// 服务器字段名。
    public let key: String
    /// 原始字段值。
    public let value: JSONValue

    /// 创建一组键值。
    public init(_ key: String, _ value: JSONValue) {
        self.key = key
        self.value = value
    }

    /// 按字段名的 Unicode 表示和值比较。
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.key.utf8.elementsEqual(rhs.key.utf8) && lhs.value == rhs.value
    }
}

/// 有序 JSON 值。相等比较包含成员顺序和数字原文。
public enum JSONValue: Codable, Equatable, Sendable {
    /// JSON null。
    case null
    /// JSON 布尔值。
    case bool(Bool)
    /// 未经浮点转换的标准 JSON 数字文本。
    case number(String)
    /// JSON 字符串。
    case string(String)
    /// JSON 数组。
    case array([JSONValue])
    /// 按服务器顺序排列的 JSON 对象成员。
    case object([JSONMember])

    /// 解析服务器的 UTF-8 JSON 字节，保留所有成员和数字原文。
    public init(data: Data) throws {
        var parser = JSONParser(data)
        self = try parser.parse()
    }

    /// 编为紧凑 UTF-8 JSON，同一有序值的编码字节固定。
    public func encoded() throws -> Data {
        var writer = JSONWriter()
        try writer.write(self)
        return writer.data
    }

    /// 从 Codable 容器中的 JSON 文本恢复原始值。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let source = try container.decode(String.self)
        do {
            try self.init(data: Data(source.utf8))
        } catch {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "快照包含无效的 JSON 文本")
        }
    }

    /// 以 JSON 文本通过 Codable 持久化，保留键序与任意精度数字。
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(String(decoding: encoded(), as: UTF8.self))
    }

    /// 比较各成员、数字原文及字符串的 Unicode 表示。
    public static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.null, .null): true
        case (.bool(let lhs), .bool(let rhs)): lhs == rhs
        case (.number(let lhs), .number(let rhs)), (.string(let lhs), .string(let rhs)):
            lhs.utf8.elementsEqual(rhs.utf8)
        case (.array(let lhs), .array(let rhs)): lhs == rhs
        case (.object(let lhs), .object(let rhs)): lhs == rhs
        default: false
        }
    }

    /// 查找对象字段。重复键均保留，查询时取最后一项。
    public subscript(key: String) -> JSONValue? {
        objectMembers?.last { $0.key.utf8.elementsEqual(key.utf8) }?.value
    }

    /// 按索引取数组成员，越界时返回 nil。
    public subscript(index: Int) -> JSONValue? {
        guard let arrayValues, arrayValues.indices.contains(index) else { return nil }
        return arrayValues[index]
    }

    /// 按原顺序取对象成员。
    public var objectMembers: [JSONMember]? {
        guard case .object(let members) = self else { return nil }
        return members
    }

    /// 取数组成员。
    public var arrayValues: [JSONValue]? {
        guard case .array(let values) = self else { return nil }
        return values
    }

    /// 取字符串值。
    public var stringValue: String? {
        guard case .string(let value) = self else { return nil }
        return value
    }

    /// 取布尔值。
    public var boolValue: Bool? {
        guard case .bool(let value) = self else { return nil }
        return value
    }

    /// 取可由 Int 精确表示的整数字面量。
    public var intValue: Int? {
        guard case .number(let text) = self else { return nil }
        return Int(text)
    }

    var objectValue: JSONValue? {
        guard case .object = self else { return nil }
        return self
    }

    func objectViews<View>(_ make: (JSONValue) -> View) -> [View]? {
        guard let values = arrayValues else { return nil }
        var views: [View] = []
        views.reserveCapacity(values.count)
        for value in values {
            guard let object = value.objectValue else { return nil }
            views.append(make(object))
        }
        return views
    }
}

/// JSON 字节格式错误。
public enum JSONValueError: Error, Equatable, Sendable {
    /// 在指定 UTF-8 字节偏移处发现无效输入。
    case invalidJSON(offset: Int)
    /// 嵌套过深，拒绝递归处理。
    case nestingLimit
    /// 程序构造了不符合 JSON 数字语法的原文。
    case invalidNumber(String)
}
