// 移植 web/src/core/album-packaging.ts 与 vendor/album-data 的录入包装命名。
import Foundation
import ObiCore

/// CD 包装预设，附引擎使用的结构资料。
public struct PackagingPreset: Equatable, Sendable {
    /// 预设标识。
    public let value: String
    /// 存储术语。
    public let label: String
    /// 结构资料。
    public let spec: JSONValue
}

private func preset(_ value: String, _ label: String, _ structure: String,
                    _ key: String? = nil, _ extra: JSONValue = .null) -> PackagingPreset {
    var spec = textFields(["structure": structure])
    if let key { spec = spec.with(key, extra) }
    return .init(value: value, label: label, spec: spec)
}

/// CD 包装选择项，顺序与网页一致。
public let PACKAGING_PRESETS: [PackagingPreset] = [
    preset("jewel", "Jewel Case", "jewel", "thickness", .string("standard")),
    preset("slimline", "Slimline Jewel Case", "jewel", "thickness", .string("slim")),
    preset("multi", "Multi-CD Jewel Case", "jewel", "thickness", .string("thick")),
    preset("card-sleeve", "Card Sleeve", "card-sleeve"),
    preset("gatefold", "Gatefold Sleeve", "gatefold", "panels", .number("2")),
    preset("digisleeve", "Digisleeve", "gatefold", "panels", .number("3")),
    preset("digipak", "Digipak", "digipak", "panels", .number("2")),
    preset("digibook", "Digibook", "digibook"),
    preset("rigid-box", "Rigid Box", "rigid-box"),
    preset("mini-lp", "Mini LP Sleeve", "card-sleeve", "miniLP", .bool(true)),
]

/// 包装预设的中文名。
public let PACKAGING_ZH = [
    "jewel": "标准塑料盒", "slimline": "薄塑料盒", "multi": "多碟厚塑料盒",
    "card-sleeve": "单口纸套", "gatefold": "对折纸套", "digisleeve": "三折纸套",
    "digipak": "纸盒带托盘", "digibook": "精装书本", "rigid-box": "硬纸盒", "mini-lp": "迷你 LP 纸套",
    "other": "其他包装",
].merging(Dictionary(uniqueKeysWithValues: VINYL_PACKAGING.map { ($0.value, $0.zh) })) { current, _ in current }

private let catalogKinds = [
    "jewel case": "jewel", "super jewel box": "jewel", "super jewel case": "jewel",
    "slim jewel case": "slimline", "slimline jewel case": "slimline", "fatbox": "multi",
    "cardboard/paper sleeve": "card-sleeve", "paper sleeve": "card-sleeve", "card sleeve": "card-sleeve",
    "gatefold cover": "gatefold", "digipack": "digipak", "digipak": "digipak",
    "book": "digibook", "digibook": "digibook", "box": "rigid-box",
]
private let otherZH = [
    "keep case": "DVD 式塑料盒", "snap case": "卡扣塑料盒", "plastic sleeve": "塑料软套",
    "discbox slider": "抽拉纸盒", "longbox": "长纸盒", "clamshell case": "翻盖塑料盒", "metal tin": "铁盒",
    "none": "无包装", "other": "其他包装",
]

/// 按结构、折数及外套等资料生成包装术语。
public func packagingName(_ kind: String, spec: JSONValue? = nil) -> String {
    let panels = spec?["panels"]?.intValue ?? 2
    var name: String
    switch kind {
    case "jewel":
        switch spec?.text("thickness") {
        case "slim": name = "Slimline Jewel Case"
        case "thick": name = "Multi-CD Jewel Case"
        default: name = "Jewel Case"
        }
    case "gatefold": name = panels == 2 ? "Gatefold Sleeve" : "Digisleeve"
    case "card-sleeve", "digipak", "digibook", "rigid-box":
        name = PACKAGING_PRESETS.first { $0.value == kind }?.label ?? ""
    default: return ""
    }
    if (kind == "gatefold" || kind == "digipak"), panels > 2 {
        name = "\(Decimal(panels) * 2)-panel " + name
    }
    if spec?["miniLP"]?.boolValue == true { name = kind == "card-sleeve" ? "Mini LP Sleeve" : name + " · Mini LP" }
    if spec?["slipcase"]?.boolValue == true { name += " + Slipcase" }
    return name
}

func resolvedPackaging(_ version: String, _ spec: JSONValue?) -> JSONValue {
    guard vinylPackagingKind(version).isEmpty else { return .emptyObject }
    return legacyPackaging(version).overlay(spec ?? .emptyObject)
}

/// 包装术语或旧标签对应的预设，未知非空标签归为其他。
public func packagingKind(_ text: String) -> String {
    let normalized = text.nfkc.trimmed.lowercased()
    if normalized.isEmpty { return "" }
    let vinyl = vinylPackagingKind(normalized)
    if !vinyl.isEmpty { return vinyl }
    if let preset = PACKAGING_PRESETS.first(where: { $0.label.lowercased() == normalized }) { return preset.value }
    if let kind = catalogKinds[normalized] { return kind }
    let spec = resolvedPackaging(text, nil)
    switch spec.text("structure") {
    case "jewel":
        switch spec.text("thickness") {
        case "slim": return "slimline"
        case "thick": return "multi"
        default: return "jewel"
        }
    case "card-sleeve": return spec["miniLP"]?.boolValue == true ? "mini-lp" : "card-sleeve"
    case "gatefold": return (spec["panels"]?.intValue ?? 2) > 2 ? "digisleeve" : "gatefold"
    case "": return "other"
    case let kind: return kind
    }
}

/// 可显示的包装名，保留未知的来源术语。
public func formatPackagingName(_ version: String, _ spec: JSONValue?) -> String {
    if spec?.text("structure") == "unknown" { return "待核对" }
    let resolved = resolvedPackaging(version, spec)
    let name = packagingName(resolved.text("structure"), spec: resolved)
    return name.isEmpty ? version : name
}

/// 已确认包装名，未知占位返回空串。
public func confirmedPackagingName(_ version: String, _ spec: JSONValue?, catalog: String = "") -> String {
    if spec?.text("structure") == "unknown" || version.trimmed == "待核对" { return "" }
    func known(_ text: String) -> Bool {
        !text.isEmpty && !text.matches(#"(?i)^(?:\[?unknown\]?|待核对|不清楚)$"#)
    }
    let physical = formatPackagingName(version, spec).trimmed
    if known(physical) { return physical }
    return known(catalog.trimmed) ? catalog.trimmed : ""
}

/// 包装图标、中文显示名及来源术语。
public struct PackagingDisplay: Equatable, Sendable {
    /// 图标键。
    public let kind: String
    /// 中文名。
    public let name: String
    /// 与中文名不同的原术语。
    public let term: String
}

/// 生成包装显示资料。
public func packagingDisplay(_ text: String) -> PackagingDisplay {
    let kind = packagingKind(text)
    let name = kind == "other" ? otherZH[text.nfkc.trimmed.lowercased()] ?? text.trimmed : PACKAGING_ZH[kind] ?? ""
    return .init(kind: kind, name: name, term: name == text.trimmed ? "" : text.trimmed)
}

/// 带入候选包装，黑胶优先转换为黑胶预设（forms/record/context.ts）。
public func initialPackaging(_ info: JSONValue) -> String {
    let text = info.text("packaging")
    return recordMedium(info) == .vinyl ? vinylPackagingFromCatalog(text) : text
}
