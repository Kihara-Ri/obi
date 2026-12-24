// 库存筛选和录入共用的实物介质识别。只依赖原始发行资料。
import Foundation

/// 实物介质。
public enum PhysicalMedium: String, CaseIterable, Sendable {
    /// CD。
    case cd
    /// 黑胶。
    case vinyl
    /// 其他实物。
    case other

    /// 手动确认时写入的格式。
    public var format: String {
        switch self {
        case .cd: "CD"
        case .vinyl: "Vinyl"
        case .other: "Other"
        }
    }

    /// 界面显示名。
    public var label: String {
        switch self {
        case .cd: "CD"
        case .vinyl: "黑胶"
        case .other: "其他"
        }
    }
}

// JS 的 \b 和 \d 以 ASCII 字符为界，尤其是「LP黑胶」一类混排格式。
package let vinylSizePattern = #"(?<![0-9.])(7|10|12)\s*(?:″|"|”|inch|in(?![A-Za-z0-9_])|吋|寸)"#
private let vinylPattern = #"(?i)vinyl|(?<![A-Za-z0-9_])lp(?![A-Za-z0-9_])|黑胶|レコード|アナログ|"# + vinylSizePattern

extension PhysicalMedium {
    package static func digital(_ text: String, includingUnknown: Bool = false) -> Bool {
        let words = "digital|file|mp3|flac|wav|download" + (includingUnknown ? "|unknown|unspecified|none" : "")
        let pattern = "(?i)(?<![A-Za-z0-9_])(?:\(words))(?![A-Za-z0-9_])"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    package static func parse(_ text: String?) -> Self? {
        let value = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return nil }
        if value.range(of: vinylPattern, options: .regularExpression) != nil { return .vinyl }
        return value.lowercased().contains("cd") ? .cd : .other
    }

    package static func formats(_ info: JSONValue?) -> [String] {
        (info?["media"]?.arrayValues ?? []).map { $0["format"]?.stringValue ?? "" }
    }

    /// 整体格式优先，各碟格式其次；无介质的旧记录沿用 CD。
    package static func recorded(_ info: JSONValue?) -> Self {
        parse(info?["format"]?.stringValue) ?? formats(info).lazy.compactMap(parse).first ?? .cd
    }
}
