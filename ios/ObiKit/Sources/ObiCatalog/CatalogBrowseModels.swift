// 公开目录的解码与分组，对照 web/src/pages/LookupText.tsx 和 forms/ReserveArtistWorks.tsx。
import Foundation
import ObiCore
import ObiEntry

public struct CatalogAlbum: Decodable, Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let artist: String
    public let year: String
    public let kind: String
    public let source: String
    public let cover: String
    public let coverSource: String?

    public var kindLabel: String {
        switch kind {
        case "album": "专辑"
        case "ep": "EP"
        case "single": "单曲"
        default: ""
        }
    }

    public var sourceLabel: String { lookupSourceName(source) }

    public var supportsAbout: Bool { source == "musicbrainz" || source == "discogs" }

    public var sourceURL: URL? {
        switch source {
        case "musicbrainz": URL(string: "https://musicbrainz.org")?.appending(path: "release-group/" + id)
        case "discogs": URL(string: "https://www.discogs.com")?.appending(path: "master/" + lookupBarcodeDigits(id))
        default: nil
        }
    }

    public var caaURL: URL? {
        guard source == "musicbrainz", UUID(uuidString: id) != nil else { return nil }
        return URL(string: "https://coverartarchive.org/release-group/\(id)/front-250")
    }
}

public struct CatalogArtist: Decodable, Identifiable, Equatable, Sendable {
    public let mbid: String
    public let name: String
    public let type: String?
    public let area: String?
    public let disambiguation: String?
    public var id: String { mbid }

    public var subtitle: String {
        let names = [
            "Person": "个人艺人", "Group": "组合", "Orchestra": "管弦乐团",
            "Choir": "合唱团", "Character": "角色", "Other": "其他",
        ]
        let parts = [type.map { names[$0] ?? $0 }, area, disambiguation]
            .compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? "艺人" : parts.joined(separator: " · ")
    }
}

public enum CatalogCategory: String, Decodable, CaseIterable, Sendable {
    case album, ep, single, live, compilation, other

    public var label: String {
        switch self {
        case .album: "专辑"
        case .ep: "EP"
        case .single: "单曲"
        case .live: "现场"
        case .compilation: "精选"
        case .other: "其他"
        }
    }
}

public struct CatalogWork: Decodable, Equatable, Sendable {
    public let mbid: String
    public let title: String
    public let firstReleaseDate: String?
    public let category: CatalogCategory

    public func album(artist: CatalogArtist) -> CatalogAlbum {
        .init(id: mbid, title: title, artist: artist.name, year: String((firstReleaseDate ?? "").prefix(4)),
              kind: category.rawValue, source: "musicbrainz",
              cover: CatalogArtwork.path(workID: mbid) ?? "", coverSource: "caa")
    }
}

public enum CatalogWorks {
    public static func sortedUnique(_ works: [CatalogWork]) -> [CatalogWork] {
        var seen = Set<String>()
        return works.filter { seen.insert($0.mbid).inserted }.sorted { a, b in
            let left = a.firstReleaseDate ?? "9999-12-31"
            let right = b.firstReleaseDate ?? "9999-12-31"
            if left != right { return left < right }
            let titleOrder = a.title.lowercased().compare(b.title.lowercased(), locale: .current)
            return titleOrder == .orderedSame ? a.mbid < b.mbid : titleOrder == .orderedAscending
        }
    }

    public static func categories(_ works: [CatalogWork]) -> [CatalogCategory] {
        CatalogCategory.allCases.filter { category in
            category == .album || works.contains { $0.category == category }
        }
    }

    public static func firstCategory(_ works: [CatalogWork]) -> CatalogCategory {
        CatalogCategory.allCases.first { category in works.contains { $0.category == category } } ?? .album
    }
}

public struct CatalogAbout: Decodable, Equatable, Sendable {
    public struct Rating: Decodable, Equatable, Sendable {
        public let value: Decimal
        public let votes: Int
    }

    public struct Intro: Decodable, Equatable, Sendable {
        public let text: String
        public let lang: String
        public let url: URL
    }

    public let genres: [String]
    public let rating: Rating?
    public let intro: Intro?
}

public struct CatalogTextResults: Equatable, Sendable {
    public let albums: [CatalogAlbum]
    public let artists: [CatalogArtist]
    public let exact: CatalogArtist?
    public let note: String
    public let albumsDown: Bool

    public var canShowOtherResults: Bool { !albums.isEmpty || artists.count > 1 }

    static func exactArtist(query: String, albums: [CatalogAlbum], artists: [CatalogArtist],
                            exactID: String?) -> CatalogArtist? {
        let name = bareName(query)
        let open = albums.contains { bareName($0.artist) == name } || !albums.contains { bareName($0.title) == name }
        return open ? artists.first { $0.id == exactID } : nil
    }

    private static func bareName(_ value: String) -> String {
        value.lowercased().replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^the ", with: "", options: .regularExpression)
    }
}

public enum CatalogArtwork {
    public static func path(workID: String) -> String? {
        UUID(uuidString: workID) == nil ? nil : "/api/artists/artwork/" + workID
    }
}

func lookupSourceName(_ raw: String) -> String {
    ReleaseSource(rawValue: raw)?.label ?? raw
}

func lookupSourceFailures(_ sources: JSONValue?) -> String {
    (sources?.objectMembers ?? []).compactMap { pair -> String? in
        guard let state = pair.value.stringValue, state != "none", state != "found" else { return nil }
        let name = lookupSourceName(pair.key)
        return state.hasPrefix(name) ? state : "\(name)：\(state)"
    }.joined(separator: "；")
}
