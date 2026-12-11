// 用模拟资料库与图片接口验证共享客户端的续期、断网和连接切换。
import Foundation
import Testing
@testable import ObiNetwork

@Test func expiredTokenRenewsOnceForConcurrentCatalogAndImage() async throws {
    let image = Data([0x89, 0x50, 0x4e, 0x47, 0x00, 0xff])
    let path = "/api/cover/0123456789abcdef.png"
    let catalogBody = #"{"candidates":[]}"#
    let stub = StubServer { request in
        switch request.url.path {
        case "/oauth/token":
            Thread.sleep(forTimeInterval: 0.05)
            return tokenReply
        case "/api/catalog/barcode":
            return StubReply(200, catalogBody)
        case path:
            return StubReply(200, body: image, headers: ["Content-Type": "image/png"])
        default:
            return nil
        }
    }
    let server = try await stub.discover()
    let store = InMemoryTokenStore()
    store.save(savedTokens(expired: true), for: server.origin)
    let provider = TokenProvider(server: server, store: store, session: stub.session, clock: { testTime })
    let api = APIClient(tokenProvider: provider, session: stub.session)

    async let lookup = api.post("/api/catalog/barcode", body: Data(#"{"barcode":"4006381333931"}"#.utf8))
    async let artwork = api.get(path)
    let (details, cover) = try await (lookup, artwork)
    #expect(details.body == Data(catalogBody.utf8))
    #expect(cover.body == image)
    #expect(cover.header("Content-Type") == "image/png")
    #expect(stub.requests(to: "/oauth/token").count == 1)
    for endpoint in ["/api/catalog/barcode", path] {
        #expect(stub.requests(to: endpoint).map { $0.header("Authorization") } == ["Bearer " + newAccessToken])
    }
}

@Test(arguments: [URLError.Code.cannotConnectToHost, .timedOut])
func unavailableRenewalKeepsCredentialsAndDoesNotRequireLogin(_ code: URLError.Code) async throws {
    let stub = StubServer { request in
        if request.url.path == "/oauth/token" { throw URLError(code) }
        return nil
    }
    let server = try await stub.discover()
    let store = InMemoryTokenStore()
    let credentials = savedTokens(expired: true)
    store.save(credentials, for: server.origin)
    let provider = TokenProvider(server: server, store: store, session: stub.session, clock: { testTime })
    let api = APIClient(tokenProvider: provider, session: stub.session) { _ in
        Issue.record("通信失败不应通知调用方重新登录")
    }
    let expected: APIError = code == .timedOut ? .timedOut : .networkUnavailable(code)
    await #expect(throws: expected) {
        try await api.post("/api/catalog/barcode", body: Data())
    }
    #expect(store.load(for: server.origin) == credentials)
    #expect(stub.requests(to: "/oauth/token").count == 1)
    #expect(stub.requests(to: "/api/catalog/barcode").isEmpty)
}

@Test func suspendingClientDrainsRenewalBeforeCredentialsCanBeReplaced() async throws {
    let renewalStarted = AsyncStream<Void>.makeStream()
    let releaseResponse = DispatchSemaphore(value: 0)
    let stub = StubServer { request in
        if request.url.path == "/oauth/token" {
            renewalStarted.continuation.yield(())
            guard releaseResponse.wait(timeout: .now() + .seconds(5)) == .success else {
                throw URLError(.timedOut)
            }
            return tokenReply
        }
        return nil
    }
    let server = try await stub.discover()
    let store = InMemoryTokenStore()
    store.save(savedTokens(expired: true), for: server.origin)
    let provider = TokenProvider(server: server, store: store, session: stub.session, clock: { testTime })
    let api = APIClient(tokenProvider: provider, session: stub.session)
    let request = Task {
        defer { renewalStarted.continuation.finish() }
        return try await api.get("/api/release-details")
    }

    var start = renewalStarted.stream.makeAsyncIterator()
    try #require(await start.next() != nil)
    let completeRenewal = Task {
        try await Task.sleep(for: .milliseconds(80))
        releaseResponse.signal()
    }
    await api.suspendAuthorization()
    #expect(store.load(for: server.origin)?.refreshToken == "new-refresh")
    try await completeRenewal.value
    await #expect(throws: CancellationError.self) { try await request.value }

    store.save(savedTokens(), for: server.origin)
    await #expect(throws: CancellationError.self) { try await api.get("/api/release-details") }
    #expect(store.load(for: server.origin) == savedTokens())
    #expect(stub.requests(to: "/api/release-details").isEmpty)
}
