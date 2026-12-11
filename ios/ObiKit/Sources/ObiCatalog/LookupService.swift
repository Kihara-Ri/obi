// 公开目录的查询编排，对照 web/src/pages/{LookupPage,LookupText,AlbumResults}.tsx 和 forms/ReserveArtistWorks.tsx。
import Foundation
import ObiCore
import ObiEntry
import ObiNetwork

public struct LookupResult: Equatable, Sendable {
    public let query: LookupQuery
    public let candidates: [ReleaseCandidate]
    public let note: String
    public let text: CatalogTextResults?
}

public struct LookupService: Sendable {
    public let entry: CatalogService

    public init(entry: CatalogService) { self.entry = entry }

    public func search(_ query: LookupQuery, medium: LookupMedium, fallback: String? = nil,
                       onFallback: @escaping @Sendable (LookupQuery) async -> Void = { _ in }) async throws -> LookupResult {
        try await withThrowingTaskGroup(of: LookupResult.self) { group in
            group.addTask { try await runSearch(query, medium: medium, fallback: fallback, onFallback: onFallback) }
            group.addTask {
                try await Task.sleep(for: .seconds(70))
                throw APIError.timedOut
            }
            defer { group.cancelAll() }
            guard let value = try await group.next() else { throw CancellationError() }
            return value
        }
    }

    private func runSearch(_ query: LookupQuery, medium: LookupMedium, fallback: String?,
                           onFallback: @Sendable (LookupQuery) async -> Void) async throws -> LookupResult {
        if case .text(let value) = query {
            return try await textResult(value)
        }
        let exact = switch query {
        case .barcode(let value): try await entry.barcode(value, medium: medium)
        case .catalog(let value): try await entry.catalogNumber(value, medium: medium)
        case .text: throw APIError.invalidResponse
        }
        let alternate = fallback?.isEmpty == false ? fallback : defaultTextFallback(for: query)
        if exact.candidates.isEmpty, let alternate {
            await onFallback(.text(alternate))
            try Task.checkCancellation()
            return try await textResult(alternate)
        }
        return .init(query: query, candidates: exact.candidates, note: lookupSourceFailures(exact.sources), text: nil)
    }

    public func searchText(_ value: String) async throws -> CatalogTextResults {
        async let albums = catalogResult { try await searchAlbums(value) }
        async let people = catalogResult { try await request("artists", fields: ["text": value], as: Artists.self) }
        let (albumsResult, artistsResult) = await (albums, people)
        try Task.checkCancellation()
        if case .failure(let error) = albumsResult, case .failure = artistsResult { throw error }
        let albumResponse = try? albumsResult.get()
        let hits = albumResponse?.hits ?? []
        let artists = try? artistsResult.get()
        let peopleHits = artists?.artists ?? []
        let sourceNote = albumResponse?.note
        let notes = [sourceNote ?? "专辑搜索暂时不可用", artists == nil ? "艺人搜索暂时不可用" : ""]
        return .init(albums: hits, artists: peopleHits, exact: CatalogTextResults.exactArtist(
            query: value, albums: hits, artists: peopleHits, exactID: artists?.exact),
            note: notes.filter { !$0.isEmpty }.joined(separator: "；"), albumsDown: sourceNote == nil)
    }

    public func about(_ album: CatalogAlbum) async throws -> CatalogAbout {
        try await request("about", fields: albumFields(album).merging(["source": album.source]) { _, new in new },
                          as: CatalogAbout.self)
    }

    public func versions(_ album: CatalogAlbum, medium: LookupMedium) async throws -> [ReleaseCandidate] {
        var fields = albumFields(album)
        fields["medium"] = medium.rawValue
        let response = try await entry.browseCatalog("versions", fields: fields)
        guard let values = response["candidates"]?.arrayValues,
              values.allSatisfy({ $0["id"]?.stringValue?.isEmpty == false && $0["releaseInfo"]?.objectMembers != nil })
        else { throw APIError.invalidResponse }
        return values.map(ReleaseCandidate.init)
    }

    public func details(_ candidate: ReleaseCandidate) async throws -> JSONValue {
        let summary = candidate.releaseInfo
        if ReleaseInfo(summary).barcodeConfirmedByUser == "1" { return summary }
        return try await mergeCatalogDetails(summary, entry.releaseDetails(id: candidate.id))
    }

    public static func representative(_ candidates: [ReleaseCandidate]) -> ReleaseCandidate? {
        candidates.first {
            let source = $0.json["source"]?.stringValue
            return source != "deezer" && source != "itunes"
        } ?? candidates.first
    }

    public func artistWorks(_ artist: CatalogArtist, offset: Int) async throws -> CatalogWorksPage {
        var attempt = 0
        while true {
            try Task.checkCancellation()
            do {
                return try await request("artist-works", fields: ["mbid": artist.id], offset: offset,
                                         as: CatalogWorksPage.self)
            } catch APIError.serverError(let response) where response.statusCode == 503 && attempt < 3 {
                attempt += 1
                try await Task.sleep(for: .milliseconds(2500))
            }
        }
    }

    private func defaultTextFallback(for query: LookupQuery) -> String? {
        query.triesTextAfterMiss ? query.value : nil
    }

    private func textResult(_ value: String) async throws -> LookupResult {
        .init(query: .text(value), candidates: [], note: "", text: try await searchText(value))
    }

    private func searchAlbums(_ value: String) async throws -> (hits: [CatalogAlbum], note: String) {
        let body = try await entry.browseCatalog("search", fields: ["text": value])
        let decoded = try JSONDecoder().decode(Albums.self, from: body.encoded())
        return (decoded.albums, lookupSourceFailures(body["sources"]))
    }

    private func albumFields(_ album: CatalogAlbum) -> [String: String] {
        ["id": album.id, "title": album.title, "artist": album.artist]
    }

    private func request<T: Decodable>(_ endpoint: String, fields: [String: String],
                                       offset: Int? = nil, as type: T.Type) async throws -> T {
        let body = try await entry.browseCatalog(endpoint, fields: fields, offset: offset)
        return try JSONDecoder().decode(type, from: body.encoded())
    }
}

public struct CatalogWorksPage: Decodable, Sendable {
    public let works: [CatalogWork]
    public let total: Int
    public let nextOffset: Int?
    public static let maxPages = 10
}

private struct Albums: Decodable, Sendable {
    let albums: [CatalogAlbum]
}

private struct Artists: Decodable, Sendable {
    let artists: [CatalogArtist]
    let exact: String?
}

private func catalogResult<T: Sendable>(_ operation: @Sendable () async throws -> T) async -> Result<T, Error> {
    do { return .success(try await operation()) }
    catch { return .failure(error) }
}
