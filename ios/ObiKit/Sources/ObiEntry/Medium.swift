// 移植 web/src/core/medium.ts，区分历史记录默认介质和资料库报告的实体介质。
import ObiCore

/// 兼容既有录入与资料库调用方。
public typealias Medium = PhysicalMedium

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

func digitalFormat(_ text: String) -> Bool { PhysicalMedium.digital(text) }

/// 从格式文字推断介质，空文字没有介质。
public func mediumOf(_ text: String?) -> Medium? { Medium.parse(text) }

func mediaFormats(_ info: JSONValue?) -> [String] { Medium.formats(info) }

/// 依次看整体格式、各碟格式，旧记录无格式时按 CD。
public func recordMedium(_ info: JSONValue? = nil) -> Medium { Medium.recorded(info) }

/// 资料库明确报告的实物格式，数字发行和未知格式返回 nil。
public func reportedMedium(_ info: JSONValue?) -> Medium? {
    let overall = info?.text("format").trimmed ?? ""
    let format = overall.isEmpty ? mediaFormats(info).first { !$0.trimmed.isEmpty } ?? "" : overall
    let kind = mediumOf(format)
    return kind == .other && PhysicalMedium.digital(format, includingUnknown: true) ? nil : kind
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
