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

private let editionNames = [
    "JP": "日版", "US": "美版", "GB": "英版", "DE": "德版", "FR": "法版", "KR": "韩版",
    "CN": "内地版", "HK": "港版", "TW": "台版", "XE": "欧版", "AU": "澳版", "XW": "全球版",
]

/// 列表地区标签，支持同版多地区。
public func displayRegion(_ country: String? = nil, legacy: String? = nil, candidates: String? = nil) -> String {
    func edition(_ code: String) -> String { editionNames[code] ?? regionName(code) + "版" }
    let code = regionCode(country)
    if !(country ?? "").trimmed.isEmpty { return code.isEmpty || code == "XU" ? "地区待核对" : edition(code) }
    let codes = (candidates ?? "").components(separatedBy: "/").map(regionCode).filter { !$0.isEmpty && $0 != "XU" }
    if codes.count > 3 { return "多地区版" }
    if !codes.isEmpty {
        var names: Set<String> = []
        return codes.map { String(edition($0).dropLast()) }.filter { names.insert($0).inserted }
            .joined(separator: "/") + "版"
    }
    return releaseRegion(legacy: legacy)
}

/// 根据副本自身的资料显示地区。
public func displayCopyRegion(_ info: JSONValue?, legacy: String? = nil) -> String {
    if let override = info?["countryOverride"]?.stringValue, !override.isEmpty { return displayRegion(override) }
    if isDigitalReference(info) || info?.text("pendingRelease") == "1" { return "地区待核对" }
    return displayRegion(info?["country"]?.stringValue, legacy: legacy, candidates: info?["regionCandidates"]?.stringValue)
}
