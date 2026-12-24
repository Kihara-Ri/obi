// 发行资料的来源与数字版判定，供库存复核和录入共同使用。
import Foundation

/// 发行资料来源。
public enum CatalogSource: String, CaseIterable, Sendable {
    /// MusicBrainz。
    case musicbrainz
    /// Discogs。
    case discogs
    /// Deezer。
    case deezer
    /// iTunes。
    case itunes
    /// 日本国会图书馆。
    case ndl

    /// 来源显示名。
    public var label: String {
        switch self {
        case .musicbrainz: "MusicBrainz"
        case .discogs: "Discogs"
        case .deezer: "Deezer"
        case .itunes: "iTunes"
        case .ndl: "国会图书馆"
        }
    }

    package var prefix: String { self == .musicbrainz ? "" : rawValue + "-" }
    package var identityKey: String {
        switch self {
        case .musicbrainz: "musicBrainzReleaseId"
        case .discogs: "discogsReleaseId"
        case .deezer: "deezerId"
        case .itunes: "itunesId"
        case .ndl: "ndlBibId"
        }
    }
}

extension CatalogSource {
    package static func bound(to info: JSONValue?) -> Self? {
        allCases.first { !(info?[$0.identityKey]?.stringValue ?? "").isEmpty }
    }

    package static func isDigitalReference(_ info: JSONValue?) -> Bool {
        guard let info else { return false }
        func text(_ key: String) -> String { info[key]?.stringValue ?? "" }
        if text("catalogKind") == "digital" || !text("itunesId").isEmpty || !text("deezerId").isEmpty {
            return true
        }
        let formats = PhysicalMedium.formats(info).filter { !$0.isEmpty }
        return (formats.isEmpty ? text("format").components(separatedBy: " + ") : formats)
            .allSatisfy { PhysicalMedium.digital($0) }
    }
}
