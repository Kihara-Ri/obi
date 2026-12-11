// 移植 web/src/core/medium.ts，区分历史记录默认介质和资料库报告的实体介质。
import ObiCore

/// 实物介质。
public enum Medium: String, CaseIterable, Sendable {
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

/// 查询时发送给资料库的介质筛选。
public enum LookupMedium: String, CaseIterable, Sendable {
    /// 自动识别。
    case auto
    /// CD。
    case cd
    /// 黑胶。
    case vinyl
    /// 其他。
    case other

    /// 界面显示名。
    public var label: String { medium?.label ?? "自动" }
    var medium: Medium? { Medium(rawValue: rawValue) }
}

// JS 的 \b 和 \d 以 ASCII 字符为界，尤其是「LP黑胶」一类混排格式。
let vinylSizePattern = #"(?<![0-9.])(7|10|12)\s*(?:″|"|”|inch|in(?![A-Za-z0-9_])|吋|寸)"#
private let vinylPattern = #"(?i)vinyl|(?<![A-Za-z0-9_])lp(?![A-Za-z0-9_])|黑胶|レコード|アナログ|"# + vinylSizePattern
private let digitalWords = "digital|file|mp3|flac|wav|download"

private func containsFormatWord(_ text: String, _ words: String) -> Bool {
    text.matches("(?i)(?<![A-Za-z0-9_])(?:\(words))(?![A-Za-z0-9_])")
}

func digitalFormat(_ text: String) -> Bool { containsFormatWord(text, digitalWords) }

/// 从格式文字推断介质，空文字没有介质。
public func mediumOf(_ text: String?) -> Medium? {
    let value = (text ?? "").trimmed
    if value.isEmpty { return nil }
    if value.matches(vinylPattern) { return .vinyl }
    return value.lowercased().contains("cd") ? .cd : .other
}

func mediaFormats(_ info: JSONValue?) -> [String] {
    (info?["media"]?.arrayValues ?? []).map { $0.text("format") }
}

/// 依次看整体格式、各碟格式，旧记录无格式时按 CD。
public func recordMedium(_ info: JSONValue? = nil) -> Medium {
    mediumOf(info?.text("format")) ?? mediaFormats(info).lazy.compactMap(mediumOf).first ?? .cd
}

/// 资料库明确报告的实物格式，数字发行和未知格式返回 nil。
public func reportedMedium(_ info: JSONValue?) -> Medium? {
    let overall = info?.text("format").trimmed ?? ""
    let format = overall.isEmpty ? mediaFormats(info).first { !$0.trimmed.isEmpty } ?? "" : overall
    let kind = mediumOf(format)
    return kind == .other && containsFormatWord(format, digitalWords + "|unknown|unspecified|none") ? nil : kind
}

/// 合并同版本的详情，保留摘要的条码及详情未提供的格式。
public func mergeCatalogDetails(_ summary: JSONValue, _ details: JSONValue) -> JSONValue {
    var info = summary.overlay(details)
    if !summary.text("barcode").isEmpty { info = info.withText("barcode", summary.text("barcode")) }
    if details.text("format").isEmpty && !mediaFormats(details).contains(where: { !$0.isEmpty }) {
        info = .object((info.objectMembers ?? []).filter { $0.key != "format" }
                       + (summary.retaining(["format"]).objectMembers ?? []))
    }
    return info
}

/// 候选未报告实物格式时沿用明确的查询介质。
public func withLookupMedium(_ info: JSONValue, _ medium: LookupMedium) -> JSONValue {
    guard let physical = medium.medium, reportedMedium(info) == nil else { return info }
    return info.withText("format", physical.format)
}
