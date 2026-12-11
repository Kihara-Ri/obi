// 验证轮换并发、持久化失败恢复及必须重新登录的状态。
import Foundation
import Synchronization
import Testing
@testable import ObiNetwork

let testTime = Date(timeIntervalSince1970: 1_800_000_000)
let oldAccessToken = "old-access"
let newAccessToken = "new-access"
let tokenReply = StubReply(200, """
    {"access_token":"new-access","refresh_token":"new-refresh","token_type":"Bearer","expires_in":900,"scope":"app:ledger"}
    """)

func savedTokens(expired: Bool = false, refresh: String? = "old-refresh") -> OAuthTokens {
    OAuthTokens(
        accessToken: oldAccessToken, refreshToken: refresh,
        expiresAt: testTime.addingTimeInterval(expired ? 0 : 900), clientID: "fixture-client"
    )
}

@Test func tenConcurrentAPIRequestsRenewOnlyOnce() async throws {
    let store = InMemoryTokenStore()
    let refresh = "old+ &/续期"
    let clientID = "fixture-client"
    let stub = StubServer { request in
        switch request.url.path {
        case "/oauth/token":
            Thread.sleep(forTimeInterval: 0.05)
            return tokenReply
        case "/api/state":
            #expect(request.header("Authorization") == "Bearer " + newAccessToken)
            let origin = try ServerDiscovery.normalize("https://" + (request.url.host ?? ""))
            #expect(store.load(for: origin)?.refreshToken == "new-refresh")
            return StubReply(200, "{}")
        default:
            return nil
        }
    }
    let server = try await stub.discover()
    store.save(savedTokens(expired: true, refresh: refresh), for: server.origin)
    let provider = TokenProvider(server: server, store: store, session: stub.session, clock: { testTime })
    let client = APIClient(tokenProvider: provider, session: stub.session)
    try await withThrowingTaskGroup(of: Int.self) { group in
        for _ in 0..<10 {
            group.addTask { try await client.get("/api/state").statusCode }
        }
        var statuses: [Int] = []
        for try await status in group { statuses.append(status) }
        #expect(statuses == Array(repeating: 200, count: 10))
    }

    let request = try #require(stub.requests(to: "/oauth/token").only)
    #expect(stub.requests(to: "/api/state").count == 10)
    #expect(request.method == "POST")
    #expect(request.header("Content-Type") == "application/x-www-form-urlencoded")
    #expect(request.header("Authorization") == nil)
    let form = String(decoding: try #require(request.body), as: UTF8.self)
    #expect(form.contains("refresh_token=old%2B+%26%2F"))
    #expect(form.formParameters() == [
        "grant_type": "refresh_token", "refresh_token": refresh,
        "client_id": clientID, "resource": server.resource.absoluteString,
    ])
    #expect(store.load(for: server.origin) == OAuthTokens(
        accessToken: newAccessToken, refreshToken: "new-refresh",
        expiresAt: testTime.addingTimeInterval(900), clientID: clientID
    ))
    // 迟到的旧令牌 401 应复用已保存的新令牌。
    #expect(try await provider.accessToken(rejectedToken: oldAccessToken) == newAccessToken)
    #expect(stub.requests(to: "/oauth/token").count == 1)
}

@Test func invalidGrantClearsTheStoredPair() async throws {
    let stub = StubServer { request in
        request.url.path == "/oauth/token" ? StubReply(400, #"{"error":"invalid_grant"}"#) : nil
    }
    let server = try await stub.discover()
    let store = InMemoryTokenStore()
    store.save(savedTokens(expired: true), for: server.origin)
    let provider = TokenProvider(server: server, store: store, session: stub.session, clock: { testTime })
    await #expect(throws: APIError.requiresLogin) { try await provider.accessToken() }
    #expect(store.load(for: server.origin) == nil)
    await #expect(throws: APIError.requiresLogin) { try await provider.accessToken() }
    #expect(stub.requests(to: "/oauth/token").count == 1)
}

@Test func onceApprovalWorksUntilItExpires() async throws {
    let stub = StubServer()
    let server = try await stub.discover()
    let store = InMemoryTokenStore()
    let instant = Mutex(testTime)
    store.save(savedTokens(refresh: nil), for: server.origin)
    let provider = TokenProvider(server: server, store: store, session: stub.session, clock: { instant.withLock { $0 } })
    #expect(try await provider.accessToken() == oldAccessToken)
    instant.withLock { $0 = testTime.addingTimeInterval(900) }
    await #expect(throws: APIError.requiresLogin) { try await provider.accessToken() }
    #expect(store.load(for: server.origin) == nil)
    #expect(stub.requests(to: "/oauth/token").isEmpty)
}

@Test func failedStorageDoesNotReplayConsumedRefreshToken() async throws {
    let stub = StubServer { request in
        request.url.path == "/oauth/token" ? tokenReply : nil
    }
    let server = try await stub.discover()
    let store = FailFirstSaveStore()
    store.records.save(savedTokens(expired: true), for: server.origin)
    let provider = TokenProvider(server: server, store: store, session: stub.session, clock: { testTime })
    await #expect(throws: FailFirstSaveStore.Failure.self) { try await provider.accessToken() }
    #expect(store.records.load(for: server.origin)?.refreshToken == "old-refresh")
    #expect(try await provider.accessToken() == newAccessToken)
    #expect(store.records.load(for: server.origin)?.refreshToken == "new-refresh")
    #expect(stub.requests(to: "/oauth/token").count == 1)
}

private final class FailFirstSaveStore: TokenStore {
    struct Failure: Error {}
    let records = InMemoryTokenStore()
    private let shouldFail = Mutex(true)

    func load(for origin: URL) -> OAuthTokens? { records.load(for: origin) }

    func save(_ tokens: OAuthTokens, for origin: URL) throws {
        let fail = shouldFail.withLock {
            let previous = $0
            $0 = false
            return previous
        }
        if fail { throw Failure() }
        records.save(tokens, for: origin)
    }

    func delete(for origin: URL) { records.delete(for: origin) }
}
