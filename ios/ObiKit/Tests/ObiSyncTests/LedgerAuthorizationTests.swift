// 核对共享客户端的续期失效通过账本同步状态发布。
import Foundation
import ObiNetwork
@testable import ObiSync
import Testing

@MainActor @Test func catalogAuthorizationFailureUsesLedgerSyncPhase() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let tokens = InMemoryTokenStore()
    let server = StubServer { request in
        switch request.url.path {
        case "/oauth/token": return StubReply(400, #"{"error":"invalid_grant"}"#)
        case syncPath: return emptyReset()
        default: return nil
        }
    }
    let model = try await dir.restore(server, tokens: tokens)
    let origin = try #require(model.account?.origin)
    let client = try #require(model.apiClient)
    tokens.save(OAuthTokens(accessToken: "expired", refreshToken: "revoked", expiresAt: .distantPast,
                            clientID: "ios-client"), for: origin)
    await #expect(throws: APIError.requiresLogin) { try await client.get("/api/release-details") }

    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    while model.phase != .needsLogin && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(5))
    }
    #expect(model.phase == .needsLogin)
    #expect(model.apiClient === client)
    #expect(server.requests(to: "/oauth/token").count == 1)
    #expect(tokens.load(for: origin) == nil)
}
