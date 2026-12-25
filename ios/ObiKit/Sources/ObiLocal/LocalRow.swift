// 本机账本读写 JSON 行的小工具。取值口径与服务器的 Python 代码一致，见 D-074。
import Foundation
import ObiCore

/// 可修改的有序 JSON 对象，未改动的字段保持原顺序和原文。
struct LocalRow: Equatable {
    private(set) var members: [JSONMember] = []

    init(_ members: [JSONMember] = []) { self.members = members }

    init?(_ json: JSONValue?) {
        guard let members = json?.objectMembers else { return nil }
        self.members = members
    }

    var json: JSONValue { .object(members) }
    var keys: Set<String> { Set(members.map(\.key)) }
    var id: String { self["id"]?.stringValue ?? "" }
    var revision: Int { self["revision"]?.intValue ?? 0 }
    var status: String { self["status"]?.stringValue ?? "" }

    subscript(key: String) -> JSONValue? {
        get { members.first { $0.key == key }?.value }
        set {
            let index = members.firstIndex { $0.key == key }
            switch (index, newValue) {
            case (let index?, let value?): members[index] = JSONMember(key, value)
            case (let index?, nil): members.remove(at: index)
            case (nil, let value?): members.append(JSONMember(key, value))
            case (nil, nil): break
            }
        }
    }

    /// 对象数组字段，类型不符的成员忽略。
    subscript(rows key: String) -> [LocalRow] {
        get { self[key]?.arrayValues?.compactMap { LocalRow($0) } ?? [] }
        set { self[key] = .array(newValue.map(\.json)) }
    }

    func has(_ key: String) -> Bool { self[key] != nil }
    /// Python 的 str(row.get(key, ''))。
    func text(_ key: String) -> String { self[key].pythonText }

    mutating func remove(_ keys: String...) { members.removeAll { keys.contains($0.key) } }
    mutating func merge(_ other: LocalRow) { for item in other.members { self[item.key] = item.value } }
    mutating func bump() { self["revision"] = .int(revision + 1) }
}

extension JSONValue {
    static func int(_ value: Int) -> JSONValue { .number(String(value)) }
    static func strings(_ values: [String]) -> JSONValue { .array(values.map(JSONValue.string)) }
}

extension Optional where Wrapped == JSONValue {
    /// Python 的真值判断：缺失、null、空串、0、空容器都算假。
    var truthy: Bool {
        switch self {
        case nil, .null: false
        case .bool(let value): value
        case .number(let raw): (Double(raw) ?? 0) != 0
        case .string(let value): !value.isEmpty
        case .array(let items): !items.isEmpty
        case .object(let members): !members.isEmpty
        }
    }

    /// 金额与日期等可选输入的「没填」：缺失、null 或空串。
    var blank: Bool { self == nil || self == .null || self == .string("") }

    var pythonText: String {
        switch self {
        case nil: ""
        case .null: "None"
        case .bool(let value): value ? "True" : "False"
        case .number(let raw): raw
        case .string(let value): value
        case .array, .object: String(decoding: (try? self!.encoded()) ?? Data(), as: UTF8.self)
        }
    }
}

extension String {
    var stripped: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var pyLength: Int { unicodeScalars.count }
    /// Python casefold 的近似：不分大小写比较与排序。
    var folded: String { folding(options: .caseInsensitive, locale: nil) }

    /// 服务器按原始字符比较，Swift 的 == 会归并等价字形。
    func same(_ other: String) -> Bool { utf8.elementsEqual(other.utf8) }
    func precedes(_ other: String) -> Bool { unicodeScalars.lexicographicallyPrecedes(other.unicodeScalars) }

    /// 整串匹配。
    func matches(_ pattern: String) -> Bool { range(of: "\\A(?:\(pattern))\\z", options: .regularExpression) != nil }
    /// 任意位置出现，不分大小写。
    func contains(pattern: String) -> Bool {
        range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    var isRecordID: Bool { matches("[0-9a-f]{32}") }
    var isMBID: Bool { matches("[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}") }
}

/// 与服务器同样文案的校验失败，状态码决定是否算冲突。
struct LocalRuleError: LocalizedError, Equatable {
    let status: Int
    let message: String
    var errorDescription: String? { message }

    static func invalid(_ message: String) -> Self { .init(status: 400, message: message) }
    static func conflict(_ message: String) -> Self { .init(status: 409, message: message) }
    static let missing = invalid("记录不存在，请刷新页面")
}

func ensure(_ condition: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String) throws {
    guard try condition() else { throw LocalRuleError.invalid(message()) }
}
