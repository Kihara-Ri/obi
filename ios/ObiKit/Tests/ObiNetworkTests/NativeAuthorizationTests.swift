// 以服务端原生账本的授权契约检查同源、审批期限和临时会话清理。
import Foundation
import Testing
@testable import ObiNetwork

private let handle = String(repeating: "a", count: 43)
private let cookie = "album_session=" + String(repeating: "b", count: 43)

private func nativeServer(scope: String = "app:ledger", location: String = "/oauth/consent#request=" + handle,
                          loginStatus: Int = 200) -> StubServer {
    StubServer { request in
        switch request.url.path {
        case "/oauth/authorize":
            #expect(request.header("Cookie") == nil)
            return StubReply(303, headers: ["Location": location])
        case "/api/login":
            #expect(request.header("Cookie") == nil)
            let payload = try JSONDecoder().decode([String: String].self, from: request.body ?? Data())
            #expect(payload == ["code": "012345"])
            return StubReply(loginStatus, "{}", headers: ["Set-Cookie": cookie + "; Path=/; HttpOnly; Secure"])
        case "/api/oauth/consent", "/api/logout":
            #expect(request.header("Cookie") == cookie)
            if request.method == "GET" {
                #expect(request.url.query == "request=" + handle)
                return StubReply(200, """
                {"clientId":"fixture","redirectUri":"test.example.obi:/oauth","csrf":"csrf","renewable":true,
                 "scopes":[{"id":"\(scope)"}]}
                """)
            }
            #expect(request.header("Origin") == "https://" + (request.url.host ?? ""))
            return StubReply(200, #"{"redirect":"test.example.obi:/oauth?code=fixture"}"#)
        default: return nil
        }
    }
}

@MainActor private func runNative(_ server: StubServer, remember: Bool = true) async throws -> URL {
    let info = try await server.discover()
    let auth = NativeAuthorization(origin: info.origin, code: "012345", remember: remember, session: server.session)
    let attempt = try AuthorizationSession(server: info, clientID: "fixture", callbackScheme: callbackScheme)
    return try await auth.authenticate(url: attempt.authorizationURL, callbackScheme: callbackScheme)
}

@Test(arguments: [true, false]) @MainActor
func nativeApprovalHonorsDurationAndClearsSession(_ remember: Bool) async throws {
    let server = nativeServer()
    let result = try await runNative(server, remember: remember)
    #expect(result.absoluteString == "test.example.obi:/oauth?code=fixture")
    let request = try #require(server.requests(to: "/api/oauth/consent").last)
    let body = try JSONDecoder().decode([String: String].self, from: request.body ?? Data())
    #expect(body == ["decision": remember ? "remember" : "once", "csrf": "csrf", "request": handle])
    #expect(server.requests().last?.url.path == "/api/logout")
    #expect(server.requests(to: "/oauth/consent").isEmpty)
}

@Test @MainActor func nativeApprovalRejectsSubstitutionAndCleansUp() async throws {
    let server = nativeServer(scope: "other")
    await #expect(throws: APIError.invalidMetadata) { try await runNative(server) }
    #expect(server.requests(to: "/api/oauth/consent").count == 1)
    #expect(server.requests().last?.url.path == "/api/logout")
    let redirect = nativeServer(location: "https://other.example.test/oauth/consent#request=" + handle)
    await #expect(throws: APIError.invalidResponse) { try await runNative(redirect) }
    #expect(redirect.requests(to: "/api/login").isEmpty)
    let invalid = nativeServer(loginStatus: 400)
    await #expect(throws: APIError.self) { try await runNative(invalid) }
    #expect(invalid.requests(to: "/api/oauth/consent").isEmpty)
}
