// 验证 API 的单次 Bearer 重试、原始字节、条件读取及类型化错误。
import Foundation
import Testing
@testable import ObiNetwork

private let invalidTokenChallenge = #"Bearer resource_metadata="https://obi.example.test/.well-known/oauth-protected-resource/api", error="invalid_token""#

@Test func preservesWriteBytesAndKeyOnAuthenticationRetry() async throws {
    let stub = StubServer { request in
        switch request.url.path {
        case "/oauth/token":
            return tokenReply
        case "/api/records" where request.header("Authorization") == "Bearer " + oldAccessToken:
            return StubReply(401, headers: ["WWW-Authenticate": invalidTokenChallenge])
        case "/api/records":
            return StubReply(201, #"{"ok":true}"#, headers: ["Idempotent-Replay": "true", "ETag": #""abc""#])
        default:
            return nil
        }
    }
    let api = try await makeAPI(stub)
    let raw = Data("{ \"note\" : \"原始字节\", \"cost\":\"1.20\" }\n".utf8)
    let key = UUID().uuidString
    let response = try await api.post("/api/records", body: raw, idempotencyKey: key)
    #expect(response.statusCode == 201)
    #expect(response.body == Data(#"{"ok":true}"#.utf8))
    #expect(response.idempotentReplay)
    #expect(response.header("Idempotent-Replay") == "true")
    #expect(response.etag == #""abc""#)
    let writes = stub.requests(to: "/api/records")
    #expect(writes.count == 2)
    #expect(writes.map { $0.header("Authorization") } == ["Bearer " + oldAccessToken, "Bearer " + newAccessToken])
    #expect(writes.allSatisfy {
        $0.method == "POST" && $0.body == raw && $0.header("Idempotency-Key") == key
        && $0.header("Content-Type") == "application/json"
    })
    #expect(stub.requests(to: "/oauth/token").count == 1)
}

@Test(arguments: [true, false])
func neverRetriesMoreThanOnceAndRequiresInvalidTokenChallenge(hasChallenge: Bool) async throws {
    let stub = StubServer { request in
        switch request.url.path {
        case "/oauth/token": return tokenReply
        case "/api/state":
            return StubReply(401, #"{"error":"请登录后继续操作"}"#, headers: hasChallenge
                ? ["WWW-Authenticate": invalidTokenChallenge] : [:])
        default: return nil
        }
    }
    let api = try await makeAPI(stub)
    await #expect(throws: APIError.requiresLogin) { try await api.get("/api/state") }
    #expect(stub.requests(to: "/api/state").count == (hasChallenge ? 2 : 1))
    #expect(stub.requests(to: "/oauth/token").count == (hasChallenge ? 1 : 0))
}

@Test func syncPreservesCursorETagAndResponseBytes() async throws {
    let payload = #"{"cursor":"fixture","reset":true}"#
    let etag = #""fixture-body""#
    let stub = StubServer { request in
        guard request.url.path == "/api/sync/changes" else { return nil }
        if request.header("If-None-Match") == etag {
            return StubReply(304, headers: ["etag": etag])
        }
        return StubReply(200, payload, headers: ["etag": etag])
    }
    let api = try await makeAPI(stub)
    let sync = SyncAPI(client: api)
    #expect(try await sync.changes(since: nil, etag: nil) == .changes(Data(payload.utf8), etag: etag))
    let cursor = "epoch:42:opaque+ /=中文&extra"
    #expect(try await sync.changes(since: cursor, etag: nil) == .changes(Data(payload.utf8), etag: etag))
    #expect(try await sync.changes(since: cursor, etag: etag) == .notModified(etag: etag))

    let requests = stub.requests(to: "/api/sync/changes")
    try #require(requests.count == 3)
    #expect(requests[0].url.query() == nil)
    let encoded = try #require(requests[1].url.query())
    #expect(encoded.formParameters() == ["since": cursor])
    #expect(requests[2].url == requests[1].url)
    #expect(requests.map { $0.header("If-None-Match") } == [nil, nil, etag])
    #expect(requests.allSatisfy { $0.method == "GET" && $0.header("Authorization") == "Bearer " + oldAccessToken })
}

@Test(arguments: [400, 403, 409, 422, 500, 503])
func classifiesHTTPStatusAndPreservesServerErrors(status: Int) async throws {
    let message = "服务器示例文案"
    let body = #"{"error":"\#(message)"}"#
    let stub = StubServer { request in
        request.url.path == "/api/records" ? StubReply(status, body, headers: ["Idempotent-Replay": "true"]) : nil
    }
    let api = try await makeAPI(stub)
    do {
        _ = try await api.post("/api/records", body: Data("{}".utf8))
        Issue.record("预期 HTTP \(status) 返回类型化错误")
    } catch let error as APIError {
        let response: APIResponse
        switch (status, error) {
        case (400, .validationFailed(let http)), (403, .httpError(let http)),
             (409, .conflict(let http)), (422, .idempotencyMismatch(let http)),
             (500...599, .serverError(let http)):
            response = http
        default:
            Issue.record("HTTP \(status) 归类到 \(error)")
            return
        }
        #expect(error.localizedDescription == message)
        #expect(response.statusCode == status)
        #expect(response.body == Data(body.utf8))
        #expect(response.idempotentReplay)
    }
    #expect(stub.requests(to: "/api/records").only?.header("Idempotency-Key") == nil)
}

@Test(arguments: [URLError.Code.notConnectedToInternet, .timedOut, .serverCertificateUntrusted])
func classifiesTransportFailure(code: URLError.Code) async throws {
    let stub = StubServer { request in
        if request.url.path == "/api/state" { throw URLError(code) }
        return nil
    }
    let api = try await makeAPI(stub)
    let error: APIError = switch code {
    case .notConnectedToInternet: .networkUnavailable(code)
    case .timedOut: .timedOut
    default: .transport(code)
    }
    await #expect(throws: error) { try await api.get("/api/state") }
    #expect(stub.requests(to: "/api/state").count == 1)
}

@Test(arguments: ["https://other.example.test/api/state", "//other.example.test/api/state",
                  "/api/../oauth/token", "/api/%2e%2E/oauth/token", "/api/state?unexpected=1"])
func rejectsInvalidAPIPaths(path: String) async throws {
    let stub = StubServer()
    let api = try await makeAPI(stub)
    await #expect(throws: APIError.invalidAPIPath) { try await api.get(path) }
    #expect(stub.requests().count == 3)
}

@Test func doesNotFollowRedirectsWithCredentials() async throws {
    let destination = StubServer()
    let target = try #require(URL(string: destination.origin + "/api/receive"))
    let stub = StubServer { request in
        request.url.path == "/api/records"
            ? StubReply(307, headers: ["Location": target.absoluteString], redirectTo: target)
            : nil
    }
    let api = try await makeAPI(stub)
    do {
        _ = try await api.post("/api/records", body: Data("{}".utf8))
        Issue.record("预期重定向作为 HTTP 错误返回")
    } catch APIError.httpError(let response) {
        #expect(response.statusCode == 307)
    }
    #expect(destination.requests().isEmpty)
}

private func makeAPI(_ stub: StubServer) async throws -> APIClient {
    let server = try await stub.discover()
    let store = InMemoryTokenStore()
    store.save(savedTokens(), for: server.origin)
    let provider = TokenProvider(server: server, store: store, session: stub.session, clock: { testTime })
    return APIClient(tokenProvider: provider, session: stub.session)
}

@Test func restoreUsesOnlyLocalFilesAndCorrectContentType() async throws {
    let stub = StubServer { request in request.url.path.hasPrefix("/api/restore") ? StubReply(200, "{}") : nil }
    let api = try await makeAPI(stub)
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try Data("{}".utf8).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    for archive in [false, true] {
        _ = try await api.restoreBackup(file: file, archive: archive)
        let path = archive ? "/api/restore-archive" : "/api/restore"
        let request = try #require(stub.requests(to: path).first)
        #expect(request.method == "POST")
        #expect(request.header("Content-Type") == (archive ? "application/zip" : "application/json"))
        #expect(request.header("Authorization") == "Bearer " + oldAccessToken)
    }
    await #expect(throws: APIError.self) {
        try await api.restoreBackup(file: URL(string: "https://example.test/")!, archive: true)
    }
}
