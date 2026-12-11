// 核对 401 续期、退避、试尽重试和取消后的进度，对照 web/src/hooks/useReleaseCheck.ts。
import Foundation
import ObiNetwork
import Testing
@testable import ObiArtist

@Test @MainActor func releaseCheckEndsAfterAuthenticationReplay() async throws {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [ReleaseCheckProtocol.self]
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }
    let server = try JSONDecoder().decode(DiscoveredServer.self, from: Data("""
    {"origin":"https://obi.example.test","apiLevel":1,"resource":"https://obi.example.test/api",
     "authorizationEndpoint":"https://obi.example.test/oauth/authorize",
     "tokenEndpoint":"https://obi.example.test/oauth/token",
     "registrationEndpoint":"https://obi.example.test/oauth/register",
     "revocationEndpoint":"https://obi.example.test/oauth/revoke"}
    """.utf8))
    let store = InMemoryTokenStore()
    store.save(OAuthTokens(accessToken: "old", refreshToken: "refresh",
                           expiresAt: .distantFuture, clientID: "sample"), for: server.origin)
    let provider = TokenProvider(server: server, store: store, session: session)
    let service = ArtistService(client: APIClient(tokenProvider: provider, session: session))
    let library = ArtistLibrary(name: "Sample Artist")
    await library.load(service, refresh: false)
    #expect(library.verification?.pending == 1)

    await library.checkReleases(service, round: library.checkRound)

    #expect(store.load(for: server.origin)?.accessToken == "renewed")
    #expect(library.checkStatus == .idle)
    #expect(library.verification?.pending == 0)
    #expect(library.verification?.link(for: "copy")?.workID == "work")
}

@Test @MainActor func releaseCheckExhaustsBackoffAndManualRetryEndsProgress() async throws {
    let library = ArtistLibrary(name: "Sample Artist")
    var attempts = 0
    var waits: [Duration] = []
    let result = try ArtistReleaseChecks(data: Data(#"{"pendingReleaseChecks":0}"#.utf8))
    await library.driveReleaseChecks(round: library.checkRound, pending: 1, fetch: {
        attempts += 1
        throw APIError.requiresLogin
    }, wait: {
        #expect(library.checkStatus == .retrying(1))
        waits.append($0)
    })

    #expect(attempts == 4)
    #expect(waits == [.seconds(6), .seconds(15), .seconds(30)])
    #expect(library.checkStatus == .failed(1))

    library.retryChecks()
    await library.driveReleaseChecks(round: library.checkRound, pending: 1, fetch: { result },
                                     wait: { _ in Issue.record("完成后仍等待重试") })
    #expect(library.checkStatus == .idle)
}

@Test @MainActor func cancelledReleaseCheckClearsProgressAndDoesNotPublishOldResults() async throws {
    let library = ArtistLibrary(name: "Sample Artist")
    await library.driveReleaseChecks(round: library.checkRound, pending: 1, fetch: {
        throw ArtistReadError.offline
    }, wait: {
        _ in throw CancellationError()
    })
    #expect(library.checkStatus == .idle)

    let old = try ArtistReleaseChecks(data: Data(#"{"pendingReleaseChecks":0}"#.utf8))
    await library.driveReleaseChecks(round: library.checkRound, pending: 1, fetch: {
        await library.load(nil, refresh: false)
        return old
    }, wait: { _ in Issue.record("上一轮结果启动了重试") })

    #expect(library.checkStatus == .idle)
    #expect(library.verification == nil)
}

private final class ReleaseCheckProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == "obi.example.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        var headers: [String: String] = ["Content-Type": "application/json"]
        let reply: (Int, String)
        switch url.path {
        case "/api/artists/profile":
            reply = (200, #"{"status":"bound","identities":{"artistMbid":"artist"},"pendingReleaseChecks":1}"#)
        case "/api/artists/catalog":
            reply = (200, #"{"artistMbid":"artist","offset":0,"returned":0,"total":0,"works":[],"complete":true}"#)
        case "/api/artists/release-check" where request.value(forHTTPHeaderField: "Authorization") == "Bearer old":
            headers["WWW-Authenticate"] = #"Bearer error="invalid_token""#
            reply = (401, "{}")
        case "/oauth/token":
            reply = (200, #"{"access_token":"renewed","token_type":"Bearer","expires_in":3600,"refresh_token":"next"}"#)
        case "/api/artists/release-check" where request.value(forHTTPHeaderField: "Authorization") == "Bearer renewed":
            reply = (200, #"{"pendingReleaseChecks":0,"workLinks":{"copy":{"releaseGroupMbid":"work","state":"release"}}}"#)
        default:
            reply = (400, "{}")
        }
        let response = HTTPURLResponse(url: url, statusCode: reply.0, httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.1.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
