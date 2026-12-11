// 移植 web/src/core/vinyl.ts 的黑胶包装、规格及保存规则。
import Foundation
import ObiCore

/// 黑胶包装选项。
public struct VinylPackaging: Equatable, Sendable {
    /// 图标标识。
    public let value: String
    /// 存储术语。
    public let label: String
    /// 中文显示名。
    public let zh: String
}

/// 黑胶包装预设，不含 CD 的结构资料。
public let VINYL_PACKAGING: [VinylPackaging] = [
    .init(value: "lp-single", label: "Single Jacket", zh: "单封套"),
    .init(value: "lp-gatefold", label: "Gatefold Jacket", zh: "对开封套"),
    .init(value: "lp-box", label: "Box Set", zh: "套装盒"),
]

/// 黑胶尺寸选项（英寸）。
public let VINYL_SIZES = ["7", "10", "12"]
/// 黑胶转速选项。
public let VINYL_SPEEDS: [EntryOption] = [
    .init(value: "33", label: "33⅓"), .init(value: "45", label: "45"), .init(value: "78", label: "78"),
]

/// 黑胶品相选项。
public struct VinylGrade: Equatable, Sendable {
    /// 分级代码。
    public let value: String
    /// 显示名。
    public var label: String { value }
    /// 分级提示。
    public let hint: String
}

/// 唱片和封套使用的 Goldmine 分级。
public let GRADES: [VinylGrade] = [
    .init(value: "M", hint: "全新未拆"), .init(value: "NM", hint: "近全新"),
    .init(value: "VG+", hint: "轻微使用痕迹"), .init(value: "VG", hint: "明显痕迹，可听"),
    .init(value: "G", hint: "磨损重"),
]

private func vinylPreset(_ text: String) -> VinylPackaging? {
    let normalized = text.nfkc.trimmed.lowercased()
    return VINYL_PACKAGING.first { $0.label.lowercased() == normalized }
}

/// 识别黑胶包装预设的键。
public func vinylPackagingKind(_ text: String) -> String { vinylPreset(text)?.value ?? "" }

/// 将可识别的资料库包装换成黑胶预设术语。
public func vinylPackagingFromCatalog(_ text: String) -> String {
    if let preset = vinylPreset(text) { return preset.label }
    let normalized = text.nfkc.trimmed.lowercased()
    if normalized.contains("gatefold") { return "Gatefold Jacket" }
    if normalized.matches(#"(?<![A-Za-z0-9_])box(?![A-Za-z0-9_])"#) { return "Box Set" }
    if normalized.matches("sleeve|jacket|cardboard") { return "Single Jacket" }
    return ""
}

/// 从发行格式识别黑胶尺寸。
public func formatSize(_ info: JSONValue?) -> String {
    let text = ([info?.text("format") ?? ""] + mediaFormats(info)).joined(separator: " ")
    guard let range = text.range(of: "(?i)" + vinylSizePattern, options: .regularExpression) else { return "" }
    return String(text[range].prefix { $0.isASCII && $0.isNumber })
}

/// 已手填尺寸优先，否则沿用资料库格式。
public func vinylSize(_ spec: JSONValue?, _ info: JSONValue?) -> String {
    let size = spec?.text("size") ?? ""
    return size.isEmpty ? formatSize(info) : size
}

private func speedLabel(_ spec: JSONValue?) -> String {
    VINYL_SPEEDS.first { $0.value == spec?.text("speed") }?.label ?? ""
}

/// 显示黑胶尺寸、转速和彩胶说明。
public func vinylSpecText(_ spec: JSONValue?, _ info: JSONValue?) -> String {
    let size = vinylSize(spec, info), speed = speedLabel(spec), color = spec?.text("color") ?? ""
    return [size.isEmpty ? "" : size + "″", speed.isEmpty ? "" : speed + " 转",
            color.isEmpty ? "" : "彩胶（\(color)）"].filter { !$0.isEmpty }.joined(separator: " · ")
}

/// 显示唱片和封套品相。
public func gradeText(_ spec: JSONValue?) -> String {
    [("mediaGrade", "唱片"), ("sleeveGrade", "封套")].compactMap { key, label in
        guard let value = spec?[key]?.stringValue, !value.isEmpty else { return nil }
        return "\(label) \(value)"
    }.joined(separator: " / ")
}

/// 列表用黑胶标签。
public func vinylTag(_ spec: JSONValue?, _ info: JSONValue?) -> String {
    let size = vinylSize(spec, info)
    return size.isEmpty ? "黑胶" : size + "″ 黑胶"
}

/// 清掉空规格，保留扩展字段。
public func cleanVinyl(_ spec: JSONValue?) -> JSONValue? {
    let fields: Set<String> = ["size", "speed", "color", "mediaGrade", "sleeveGrade"]
    let values = (spec?.objectMembers ?? []).compactMap { member -> JSONMember? in
        guard fields.contains(member.key) else { return member }
        guard let text = member.value.stringValue, !text.trimmed.isEmpty else { return nil }
        return JSONMember(member.key, .string(text.trimmed))
    }
    return values.isEmpty ? nil : .object(values)
}
