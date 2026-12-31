// 移植 web/src/core/release-metadata.ts 的发行标题与副本地区归类。
import Foundation
import ObiCore

/// 去掉整个标题外围的资料库编辑方括号。
public func displayReleaseTitle(_ raw: String) -> String {
    let title = raw.trimmed
    return title.matches(#"^\[[^\[\]]+\]$"#) ? String(title.dropFirst().dropLast()).trimmed : title
}

/// 保留历史日版 / 外版分类。
public func releaseRegion(_ country: String? = nil, legacy: String? = nil) -> String {
    let code = regionCode(country)
    if !(country ?? "").trimmed.isEmpty {
        guard !["", "XW", "XU"].contains(code) else { return "" }
        return code == "JP" ? "日版" : "外版"
    }
    return legacy == "日版" || legacy == "外版" ? legacy ?? "" : ""
}

/// 按副本确认的地区或来源资料归类日版 / 外版。
public func copyPressing(_ info: JSONValue?, legacy: String? = nil) -> String {
    if let override = info?["countryOverride"]?.stringValue, !override.isEmpty { return releaseRegion(override) }
    if isDigitalReference(info) || info?.text("pendingRelease") == "1" { return "" }
    if let candidates = info?["regionCandidates"]?.stringValue, !candidates.isEmpty {
        let kinds = Set(candidates.components(separatedBy: "/").map { releaseRegion($0) })
        return kinds.count == 1 ? kinds.first ?? "" : ""
    }
    return releaseRegion(info?["country"]?.stringValue, legacy: legacy)
}

/// 展示发行地区全称；旧「外版」不代表具体地区。
public func displayRegion(_ country: String? = nil, legacy: String? = nil, candidates: String? = nil) -> String {
    let code = regionCode(country)
    if !(country ?? "").trimmed.isEmpty { return code.isEmpty || code == "XU" ? "地区待核对" : regionName(code) }
    var seen = Set<String>()
    let codes = (candidates ?? "").components(separatedBy: "/").map(regionCode)
        .filter { !$0.isEmpty && $0 != "XU" && seen.insert($0).inserted }
    if codes.count > 3 { return "多地区" }
    if !codes.isEmpty { return codes.map(regionName).joined(separator: " / ") }
    if legacy == "日版" { return "日本（待核对）" }
    return legacy == "外版" ? "地区待核对" : ""
}

/// 侧标只在会带侧标的地区写明有无；别处本来就没有，只写确实带的。地区不明时照实写。
public func obiShown(_ region: String, _ obi: String?) -> String {
    let value = obi?.trimmed ?? ""
    if value.isEmpty || value == "带侧标" || region.isEmpty || region.contains("待核对") { return value }
    return region.contains(/日本|韩国|俄罗斯|中国(?!澳门)/) ? value : ""
}

/// 根据副本自身的资料显示地区。
public func displayCopyRegion(_ info: JSONValue?, legacy: String? = nil) -> String {
    if let override = info?["countryOverride"]?.stringValue, !override.isEmpty { return displayRegion(override) }
    if isDigitalReference(info) || info?.text("pendingRelease") == "1" { return "地区待核对" }
    return displayRegion(info?["country"]?.stringValue, legacy: legacy, candidates: info?["regionCandidates"]?.stringValue)
}
