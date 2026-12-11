// 移植 web/src/core/album-packaging.ts 的旧标签识别与照片索引重映射。
import Foundation
import ObiCore

func legacyPackaging(_ version: String) -> JSONValue {
    let text = version.nfkc.lowercased().trimmed
        .replacingRegex("[‐‑‒–—−]", with: "-").replacingRegex(#"\s+"#, with: " ")
    let mini = text.matches(#"\bmini[\s-]*lp\b|ミニ[\s-]*lp"#)
    let slip = text.matches(#"\bslipcase\b|外[套盒]|スリーブケース"#)
    var spec = JSONValue.emptyObject
    if slip { spec = spec.with("slipcase", .bool(true)) }
    let jacket = mini ? spec.with("miniLP", .bool(true)) : spec
    if text.matches(#"硬[纸紙](?:板)?盒|厚(?:的)?[纸紙]盒|\brigid[\s-]*box\b|\bbox set\b"#) {
        return jacket.withText("structure", "rigid-box")
    }
    let plastic = text.matches(#"塑料盒|塑[胶膠]盒|透明盒|\bjewel[\s-]*case\b"#)
    let gatefold = text.matches(#"\bgatefold\b|見開き|对折|對折|ダブル.*紙|紙.*ダブル"#)
    let sleeve = text.matches(#"\bcard[\s-]*sleeve\b|\bpaper[\s-]*(sleeve|jacket)\b|单口|單口|シングル.*紙|紙.*シングル"#)
    let digipak = text.matches(#"\bdigi[\s-]*pa(?:c)?k\b"#)
    if plastic {
        if gatefold || sleeve || digipak { return jacket }
        let thick = text.matches(#"厚|\bfat[\s-]*box\b|\bthick\b|\bmulti[\s-]*cd\b"#)
        let slim = text.matches(#"薄|\bslim(?:line)?\b"#)
        return spec.overlay(textFields(["structure": "jewel", "thickness": thick ? "thick" : slim ? "slim" : "standard"]))
    }
    if text.matches(#"\bdigibook\b"#) { return jacket.withText("structure", "digibook") }
    let panelMatch = text.range(of: #"\b[468][\s-]*panel\b"#, options: .regularExpression)
    let panels = panelMatch.flatMap { text[$0].first?.wholeNumberValue }.map { $0 / 2 }
        ?? (text.matches(#"三折|tri[\s-]*fold"#) ? 3 : 2)
    if digipak || gatefold || text.matches(#"\bdigisleeve\b"#) {
        return jacket.withText("structure", digipak ? "digipak" : "gatefold").with("panels", .number(String(panels)))
    }
    if sleeve || text.matches(#"\bmini[\s-]*lp[\s-]*sleeve\b"#) {
        return jacket.withText("structure", "card-sleeve")
    }
    return jacket
}

/// 包装照片角色，顺序与网页一致。
public let PACKAGING_PHOTO_ROLES: [EntryOption] = [
    .init(value: "front", label: "正面"), .init(value: "back", label: "背面"),
    .init(value: "spine", label: "外侧书脊"), .init(value: "insideSpine", label: "内侧折脊"),
    .init(value: "insideLeft", label: "左中面"), .init(value: "insideRight", label: "右中面"),
    .init(value: "insideCenter", label: "第三折中面"), .init(value: "insideExtra", label: "第四折中面"),
    .init(value: "disc", label: "盘面"), .init(value: "outer", label: "Slipcase 外套"),
    .init(value: "disc2", label: "盘面 2"), .init(value: "disc3", label: "盘面 3"), .init(value: "disc4", label: "盘面 4"),
]

/// 按照片原索引重排贴图绑定与区域。
public func remapPackagingPhotos(_ spec: JSONValue?, entries: [Int]) -> JSONValue? {
    guard let spec, spec != .null else { return nil }
    let roles = Set(PACKAGING_PHOTO_ROLES.map(\.value))
    let bindings = spec["photos"] ?? .emptyObject
    let regions = spec["photoRegions"] ?? .emptyObject
    var photosOut = JSONValue.object((bindings.objectMembers ?? []).filter { !roles.contains($0.key) })
    var regionsOut = JSONValue.object((regions.objectMembers ?? []).filter { !roles.contains($0.key) })
    for option in PACKAGING_PHOTO_ROLES {
        let role = option.value
        let old = bindings[role]
        let next = old?.intValue.flatMap { entries.firstIndex(of: $0) }
        if let next { photosOut = photosOut.with(role, .number(String(next))) }
        if let region = regions[role], region.truthy, next != nil || (role == "front" && old == nil) {
            regionsOut = regionsOut.with(role, region)
        }
    }
    let mapped = spec.with("photos", photosOut)
    return regions.truthy ? mapped.with("photoRegions", regionsOut) : mapped
}
