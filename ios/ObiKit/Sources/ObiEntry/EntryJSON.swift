// 用 ObiCore 的有序 JSON 表示录入资料，合并时保留未知字段及数字原文。
import Foundation
import ObiCore

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nfkc: String { precomposedStringWithCompatibilityMapping }

    func matches(_ pattern: String) -> Bool {
        range(of: pattern, options: .regularExpression) != nil
    }

    func replacingRegex(_ pattern: String, with value: String) -> String {
        replacingOccurrences(of: pattern, with: value, options: .regularExpression)
    }
}

extension JSONValue {
    static let emptyObject: Self = .object([])

    func text(_ key: String) -> String { self[key]?.stringValue ?? "" }

    func with(_ key: String, _ value: Self) -> Self {
        overlay(.object([JSONMember(key, value)]))
    }

    func withText(_ key: String, _ value: String) -> Self {
        with(key, .string(value))
    }

    func overlay(_ incoming: Self) -> Self {
        let changes = incoming.objectMembers ?? []
        let keys = Set(changes.map(\.key))
        return .object((objectMembers ?? []).filter { !keys.contains($0.key) } + changes)
    }

    func retaining(_ keys: [String]) -> Self {
        .object((objectMembers ?? []).filter { keys.contains($0.key) })
    }

    var truthy: Bool {
        switch self {
        case .null: false
        case .bool(let value): value
        case .string(let value): !value.isEmpty
        case .number(let value): Decimal(string: value) != 0
        case .array, .object: true
        }
    }

    // JSONValue 的 Codable 表示是持久化用的 JSON 文本。网络正文直接编码原始树。
    var sortedKeys: Self {
        switch self {
        case .object(let members):
            let sorted = members.enumerated().sorted {
                if $0.element.key.utf8.elementsEqual($1.element.key.utf8) {
                    return $0.offset < $1.offset
                }
                return $0.element.key.utf8.lexicographicallyPrecedes($1.element.key.utf8)
            }
            return .object(sorted.map { JSONMember($0.element.key, $0.element.value.sortedKeys) })
        case .array(let values): return .array(values.map(\.sortedKeys))
        default: return self
        }
    }
}

func textFields(_ fields: [String: String]) -> JSONValue {
    .object(fields.keys.sorted().map { JSONMember($0, .string(fields[$0]!)) })
}

/// 带存储值的界面选项。
public struct EntryOption: Equatable, Sendable {
    /// 存储值。
    public let value: String
    /// 显示名。
    public let label: String
}
