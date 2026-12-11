// 经真实 APIClient 测试公开目录端点与部分来源失效，对照 web/src/pages/LookupText.tsx。
import Foundation
import ObiCatalog
import ObiCore
import ObiEntry
import ObiNetwork
import Synchronization
import Testing

private let artistID = "00000000-0000-4000-8000-000000000001"
private let albumID = "00000000-0000-4000-8000-000000000002"
private let releaseID = "00000000-0000-4000-8000-000000000003"
private let artistReply = """
    {"artists":[{"mbid":"\(artistID)","name":"The Artist","area":"Japan","type":"Group","disambiguation":null}],"exact":"\(artistID)"}
    """
private let rawAlbum = """
    {"id":"\(albumID)","title":"The Album","artist":"The Artist","year":"2000","kind":"album","source":"musicbrainz","cover":""}
    """

@Test func publicCatalogUsesAuthenticatedRoutesAndNativeRequestShapes() async throws {
    let service = try LookupHTTPStub.service { request, body in
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer catalog-fixture-token")
        switch request.url?.path {
        case "/api/catalog/number":
            #expect(body?["catalogNumber"]?.stringValue == "ART-007")
            #expect(body?["medium"]?.stringValue == "vinyl")
            return (200, #"{"candidates":[],"sources":{"musicbrainz":"none"}}"#)
        case "/api/catalog/search":
            #expect(body?["text"]?.stringValue == "ART-007")
            #expect(body?["medium"] == nil)
            return (200, "{\"albums\":[\(rawAlbum)],\"sources\":{\"musicbrainz\":\"found\"}}")
        case "/api/catalog/artists":
            #expect(body?["text"]?.stringValue == "ART-007")
            return (200, artistReply)
        case "/api/catalog/artist-works":
            #expect(body?["mbid"]?.stringValue == artistID)
            #expect(body?["offset"]?.intValue == 20)
            return (200, """
                {"works":[{"mbid":"\(albumID)","title":"The Album","firstReleaseDate":"2000","category":"ep"}],
                 "total":21,"nextOffset":null}
                """)
        case "/api/catalog/about":
            #expect(body?["source"]?.stringValue == "musicbrainz")
            #expect(body?["id"]?.stringValue == albumID)
            #expect(body?["title"]?.stringValue == "The Album")
            #expect(body?["artist"]?.stringValue == "The Artist")
            return (200, #"{"genres":["rock"],"rating":{"value":4.5,"votes":12},"intro":null}"#)
        case "/api/catalog/versions":
            #expect(body?["id"]?.stringValue == albumID)
            #expect(body?["medium"]?.stringValue == "vinyl")
            return (200, """
                {"candidates":[{"id":"\(releaseID)","source":"musicbrainz","releaseInfo":{"format":"Vinyl","barcode":"0123"}}]}
                """)
        case "/api/release-details":
            #expect(request.httpMethod == "GET")
            let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems
            #expect(query?.contains(.init(name: "id", value: releaseID)) == true)
            #expect(query?.contains(.init(name: "medium", value: "auto")) == true)
            return (200, #"{"releaseInfo":{"barcode":"123","tracklist":["1-01 Track"]}}"#)
        default:
            Issue.record("意外路径 \(request.url?.path ?? "")")
            return (404, "{}")
        }
    }
    let result = try await service.search(.catalog("ART-007"), medium: .vinyl)
    #expect(result.query == .text("ART-007"))
    let album = try #require(result.text?.albums.first)
    let artist = try #require(result.text?.artists.first)
    #expect(result.text?.exact == artist)
    let page = try await service.artistWorks(artist, offset: 20)
    #expect(page.nextOffset == nil)
    #expect(CatalogWorks.firstCategory(page.works) == .ep)
    #expect(CatalogWorks.categories(page.works) == [.album, .ep])
    #expect(CatalogWorks.sortedUnique(page.works + page.works) == page.works)
    #expect(page.works.first?.album(artist: artist).cover == "/api/artists/artwork/" + albumID)
    let about = try await service.about(album)
    #expect(about.rating?.value == Decimal(string: "4.5"))
    let candidates = try await service.versions(album, medium: .vinyl)
    let candidate = try #require(candidates.first)
    let info = ReleaseInfo(try await service.details(candidate))
    #expect(info.barcode == "0123")
    #expect(info.format == "Vinyl")
    #expect(info.tracklist == ["1-01 Track"])
}

@Test func publicCatalogPartialFailureAndVerificationBarcodeFallback() async throws {
    let service = try LookupHTTPStub.service { request, body in
        switch request.url?.path {
        case "/api/catalog/barcode":
            #expect(body?["barcode"]?.stringValue == "4988000000021")
            #expect(body?["medium"]?.stringValue == "auto")
            return (200, #"{"candidates":[]}"#)
        case "/api/catalog/search":
            #expect(body?["text"]?.stringValue == "The Artist")
            return (503, #"{"error":"示例限流"}"#)
        case "/api/catalog/artists":
            #expect(body?["text"]?.stringValue == "The Artist")
            return (200, artistReply)
        default: return (404, "{}")
        }
    }
    let stages = Mutex<[LookupQuery]>([])
    let result = try await service.search(.barcode("4988000000021"), medium: .auto, fallback: "The Artist") { query in
        stages.withLock { $0.append(query) }
    }
    #expect(stages.withLock { $0 } == [.text("The Artist")])
    #expect(result.query == .text("The Artist"))
    #expect(result.text?.albumsDown == true)
    #expect(result.text?.note == "专辑搜索暂时不可用")
    #expect(result.text?.exact?.name == "The Artist")
}

private final class LookupHTTPStub: Sendable {
    typealias Reply = @Sendable (URLRequest, JSONValue?) -> (Int, String)
    private let host = "lookup-\(UUID().uuidString.lowercased()).example.test"
    private let session: URLSession
    private let api: APIClient

    static func service(_ reply: @escaping Reply) throws -> LookupService {
        let server = try LookupHTTPStub(reply)
        return .init(entry: CatalogService(clientProvider: { server.api }))
    }

    private init(_ reply: @escaping Reply) throws {
        let base = "https://" + host
        let server = try JSONDecoder().decode(DiscoveredServer.self, from: Data("""
            {"origin":"\(base)","apiLevel":1,"resource":"\(base)/api",
             "authorizationEndpoint":"\(base)/oauth/authorize","tokenEndpoint":"\(base)/oauth/token",
             "registrationEndpoint":"\(base)/oauth/register","revocationEndpoint":"\(base)/oauth/revoke"}
            """.utf8))
        let tokens = InMemoryTokenStore()
        tokens.save(.init(accessToken: "catalog-fixture-token", refreshToken: nil,
                          expiresAt: Date().addingTimeInterval(60), clientID: "fixture"), for: server.origin)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LookupURLProtocol.self]
        session = URLSession(configuration: config)
        let provider = TokenProvider(server: server, store: tokens, session: session)
        api = APIClient(tokenProvider: provider, session: session)
        LookupURLProtocol.handlers.withLock { $0[host] = reply }
    }

    deinit {
        session.invalidateAndCancel()
        LookupURLProtocol.handlers.withLock { $0[host] = nil }
    }
}

private final class LookupURLProtocol: URLProtocol, @unchecked Sendable {
    static let handlers = Mutex<[String: LookupHTTPStub.Reply]>([:])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let handler = Self.handlers.withLock({ $0[url.host ?? ""] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let bytes = request.httpBody ?? request.httpBodyStream.map { stream in
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while true {
                let count = stream.read(&buffer, maxLength: buffer.count)
                guard count > 0 else { return data }
                data.append(contentsOf: buffer.prefix(count))
            }
        }
        let (code, body) = handler(request, bytes.flatMap { try? JSONValue(data: $0) })
        guard let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
