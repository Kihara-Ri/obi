// 艺人响应的有序 JSON 视图，对照 web/src/core/artists.ts。
import Foundation
import ObiCore

public protocol ArtistResponse: Equatable, Sendable {
    var json: JSONValue { get }
    init(_ json: JSONValue)
}

extension ArtistResponse {
    public init(data: Data) throws {
        let json = try JSONValue(data: data)
        guard json.objectMembers != nil else { throw ArtistReadError.invalidResponse }
        self.init(json)
    }

    func string(_ key: String) -> String? { json[key]?.stringValue }
    func strings(_ key: String) -> [String] { json[key]?.arrayValues?.compactMap(\.stringValue) ?? [] }
    func rows<T: ArtistResponse>(_ key: String, _: T.Type) -> [T] {
        json[key]?.arrayValues?.filter { $0.objectMembers != nil }.map(T.init) ?? []
    }
}

public struct ArtistProfileResponse: ArtistResponse {
    public let json: JSONValue
    public init(_ json: JSONValue) { self.json = json }

    public var isBound: Bool { string("status") == "bound" }
    public var needsResolution: Bool { string("status") == "needs_resolution" }
    public var identityInvalid: Bool { string("identityError") == "invalid" }
    public var profile: ArtistProfile? {
        json["profile"].flatMap { $0.objectMembers == nil ? nil : ArtistProfile($0) }
    }
    public var identityID: String? { json["identities"]?["artistMbid"]?.stringValue }
    public var bindingMethod: String? { json["identities"]?["method"]?.stringValue }
    public var source: ArtistSourceInfo { ArtistSourceInfo(json["sourceState"] ?? .null) }
    public var verification: ArtistReleaseChecks { ArtistReleaseChecks(json) }
}

public struct ArtistProfile: ArtistResponse {
    public let json: JSONValue
    public init(_ json: JSONValue) { self.json = json }

    public var name: String? { string("name") }
    public var type: String? { string("type") }
    public var area: String? { string("area") }
    public var abbreviation: String? { string("disambiguation") }
    public var aliases: [String] { strings("aliases") }
    public var genres: [String] { strings("genres") }
    public var begin: String? { json["lifeSpan"]?["begin"]?.stringValue }
    public var end: String? { json["lifeSpan"]?["end"]?.stringValue }
    public var sourceURL: URL? { artistSourceURL(string("sourceUrl")) }
}

public struct ArtistSourceInfo: ArtistResponse {
    public let json: JSONValue
    public init(_ json: JSONValue) { self.json = json }

    public var fetchedAt: String? { string("fetchedAt") }
    public var cache: String? { string("cache") }
    public var error: String? { string("error") }
}

public struct ArtistResolveResponse: ArtistResponse {
    public let json: JSONValue
    public init(_ json: JSONValue) { self.json = json }

    public var status: String? { string("status") }
    public var candidates: [ArtistCandidate] { rows("candidates", ArtistCandidate.self).filter { !$0.id.isEmpty } }
    public var evidenceComplete: Bool { json["evidenceComplete"]?.boolValue == true }
    public var searchCount: Int? { json["searchCount"]?.intValue }
    public var error: String? { string("error") }
}

public struct ArtistCandidate: ArtistResponse, Identifiable {
    public let json: JSONValue
    public init(_ json: JSONValue) { self.json = json }

    public var id: String { string("mbid") ?? "" }
    public var name: String { string("name") ?? "" }
    public var aliases: [String] { strings("aliases") }
    public var type: String? { string("type") }
    public var area: String? { string("area") }
    public var abbreviation: String? { string("disambiguation") }
    public var hasEvidence: Bool? { json["hasEvidence"]?.boolValue }
    public var sourceURL: URL? {
        guard UUID(uuidString: id) != nil else { return nil }
        return URL(string: "https://musicbrainz.org/artist/\(id)")
    }
}

public struct ArtistCatalogPage: ArtistResponse {
    public let json: JSONValue
    public init(_ json: JSONValue) { self.json = json }

    public var identityID: String? { string("artistMbid") }
    public var roundID: String? { string("roundId") }
    public var offset: Int? { json["offset"]?.intValue }
    public var returned: Int { json["returned"]?.intValue ?? 0 }
    public var total: Int? { json["total"]?.intValue }
    public var nextOffset: Int? { json["nextOffset"]?.intValue }
    public var works: [ArtistWork] { rows("works", ArtistWork.self).filter { !$0.id.isEmpty } }
    public var complete: Bool { json["complete"]?.boolValue == true }
    public var roundError: String? { string("roundError") }
    public var source: ArtistSourceInfo { ArtistSourceInfo(json["sourceState"] ?? .null) }
}

public struct ArtistWork: ArtistResponse, Identifiable {
    public let json: JSONValue
    public init(_ json: JSONValue) { self.json = json }

    public var id: String { string("mbid") ?? "" }
    public var title: String { string("title") ?? "" }
    public var firstReleaseDate: String? { string("firstReleaseDate") }
    public var primaryType: String? { string("primaryType") }
    public var secondaryTypes: [String] { strings("secondaryTypes") }
    public var category: ArtistCategory { ArtistCategory(rawValue: string("category") ?? "") ?? .other }
    public var sourceURL: URL? { artistSourceURL(string("sourceUrl")) }
    public var artworkPath: String? {
        guard UUID(uuidString: id) != nil else { return nil }
        return "/api/artists/artwork/\(id)"
    }
}

public struct ArtistReleaseChecks: ArtistResponse {
    public let json: JSONValue
    public init(_ json: JSONValue) { self.json = json }

    public var pending: Int { json["pendingReleaseChecks"]?.intValue ?? 0 }
    public var error: String? { string("error") }
    public func link(for id: String) -> ArtistWorkLink? {
        json["workLinks"]?[id].flatMap { $0.objectMembers == nil ? nil : ArtistWorkLink($0) }
    }
    public func check(for id: String) -> String { json["copyChecks"]?[id]?.stringValue ?? "none" }
}

public struct ArtistWorkLink: ArtistResponse {
    public let json: JSONValue
    public init(_ json: JSONValue) { self.json = json }

    public var workID: String? { string("releaseGroupMbid") }
    public var artistID: String? { string("artistMbid") }
    public var state: String? { string("state") }
    public var isExact: Bool { state == "confirmed" || state == "release" }
}

private func artistSourceURL(_ raw: String?) -> URL? {
    guard let raw, let url = URL(string: raw), url.scheme == "https",
          url.host() == "musicbrainz.org", url.user() == nil, url.port == nil else { return nil }
    return url
}
