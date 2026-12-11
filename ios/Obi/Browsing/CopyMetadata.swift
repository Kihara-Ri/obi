// 对照网页的发行地区、实体识别及包装标签读取展示资料。
import Foundation
import ObiCore

struct CopyMetadata {
    let record: Record
    let info: ReleaseInfo?

    init(_ record: Record) {
        self.record = record
        info = record.releaseInfo
    }

    var isDigitalReference: Bool {
        guard let info else { return false }
        if info.catalogKind == "digital" || info.itunesId?.whenFilled != nil || info.deezerId?.whenFilled != nil {
            return true
        }

        let media = (info.media ?? []).compactMap { $0["format"]?.stringValue?.whenFilled }
        let formats = media.isEmpty ? (info.format ?? "").components(separatedBy: " + ") : media
        return formats.allSatisfy(Self.isDigitalFormat)
    }

    var catalogNumber: String? {
        guard !isDigitalReference, let raw = info?.catalogNumber else { return nil }
        var seen = Set<String>()
        let parts = raw.components(separatedBy: "/").compactMap(\.whenFilled).filter { seen.insert($0).inserted }
        guard !parts.isEmpty else { return nil }
        let visible = parts.prefix(2).joined(separator: " / ")
        return parts.count > 2 ? "\(visible) +\(parts.count - 2)" : visible
    }

    var region: String? {
        if let override = info?.countryOverride?.whenFilled { return Self.regionName(override) }
        if isDigitalReference || info?.pendingRelease == "1" { return "地区待核对" }
        if let country = info?.country?.whenFilled { return Self.regionName(country) }
        if let raw = info?.regionCandidates?.whenFilled {
            let candidates = raw.components(separatedBy: "/").compactMap(\.whenFilled).map(Self.regionName)
            let known = candidates.filter { $0 != "地区待核对" }
            if known.count > 3 { return "多地区版" }
            if !known.isEmpty { return known.joined(separator: " / ") }
        }
        return record.pressing?.whenFilled
    }

    var catalogPackaging: String? {
        guard !isDigitalReference else { return nil }
        return info?.packaging?.whenFilled
    }

    var physicalPackaging: String? {
        let spec = record.packaging
        let structure = spec?["structure"]?.stringValue
        let description: String?
        switch structure {
        case "jewel":
            switch spec?["thickness"]?.stringValue {
            case "slim": description = "薄塑料盒"
            case "thick": description = "多碟厚塑料盒"
            default: description = "标准塑料盒"
            }
        case "card-sleeve":
            description = spec?["miniLP"]?.boolValue == true ? "迷你 LP 纸套" : "单口纸套"
        case "gatefold":
            description = (spec?["panels"]?.intValue ?? 2) > 2 ? "三折纸套" : "对折纸套"
        case "digipak": description = "纸盒带托盘"
        case "digibook": description = "精装书本"
        case "rigid-box": description = "硬纸盒"
        case "unknown": return "包装待核对"
        default: description = record.version?.whenFilled
        }
        return description ?? catalogPackaging
    }

    var sourceName: String? {
        if info?.unofficial == "1" { return "非官方发行（私版）· 无资料库条目" }
        if info?.musicBrainzReleaseId?.whenFilled != nil { return "MusicBrainz" }
        if info?.discogsReleaseId?.whenFilled != nil { return "Discogs" }
        if info?.ndlBibId?.whenFilled != nil { return "国会图书馆" }
        if info?.deezerId?.whenFilled != nil { return "Deezer" }
        if info?.itunesId?.whenFilled != nil { return "iTunes" }
        return nil
    }

    private static func isDigitalFormat(_ format: String) -> Bool {
        format.lowercased().firstMatch(of: /\b(digital|file|mp3|flac|wav|download)\b/) != nil
    }

    private static func regionName(_ source: String) -> String {
        let code = source.uppercased() == "UK" ? "GB" : source.uppercased()
        let names = ["HK": "中国香港", "TW": "中国台湾", "MO": "中国澳门", "XE": "欧洲", "XW": "全球"]
        if code == "XU" { return "地区待核对" }
        if let name = names[code] ?? Locale(identifier: "zh-Hans").localizedString(forRegionCode: code), name != code {
            return "\(name)（\(code)）"
        }
        return source
    }
}
