// 为同步测试提供隔离目录、授权回调和服务端固定样本。
import Foundation
import ObiCore
import ObiNetwork
@testable import ObiSync
import Testing

struct TestDirectory {
    let url = FileManager.default.temporaryDirectory.appending(path: "ObiSyncTests-\(UUID())")

    func cleanUp() { try? FileManager.default.removeItem(at: url) }

    func read<Value: Decodable>(_ type: Value.Type, _ filename: String) throws -> Value {
        try JSONDecoder().decode(type, from: Data(contentsOf: url.appending(path: filename)))
    }

    @MainActor
    func session(_ server: StubServer, tokens: InMemoryTokenStore = InMemoryTokenStore()) -> AccountSession {
        AccountSession(directory: url, tokens: tokens, callbackScheme: "io.github.example.obi",
                       clientName: "Obi 测试", session: server.session)
    }

    @MainActor
    func restore(_ server: StubServer, pending: [PendingOperation] = [],
                 tokens: InMemoryTokenStore = InMemoryTokenStore()) async throws -> LedgerModel {
        let session = session(server, tokens: tokens)
        let found = try await server.discover()
        let account = AccountInfo(origin: found.origin, clientID: "ios-client", signedInAt: Date())
        let credentials = OAuthTokens(accessToken: "stub-access", refreshToken: nil,
                                      expiresAt: .distantFuture, clientID: account.clientID)
        let disk = LedgerDisk(directory: url)
        try await disk.saveAccount(account, server: found, tokens: credentials, store: tokens)
        _ = try await disk.editQueue { $0 = pending }
        return try #require(session.restore())
    }
}

struct StubWeb: WebAuthenticating {
    enum Outcome: Sendable { case approved, denied, cancelled }

    var outcome: Outcome = .approved

    @MainActor
    func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        if outcome == .cancelled { throw CancellationError() }
        let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let state = try #require(query.first { $0.name == "state" }?.value)
        let redirect = try #require(query.first { $0.name == "redirect_uri" }?.value)
        let resource = try #require(query.first { $0.name == "resource" }?.value)
        #expect(redirect == "\(callbackScheme):/oauth")
        #expect(query.contains(.init(name: "scope", value: "app:ledger")))
        #expect(query.contains(.init(name: "code_challenge_method", value: "S256")))
        var callback = try #require(URLComponents(string: redirect))
        callback.queryItems = [
            .init(name: "state", value: state),
            .init(name: "iss", value: String(resource.dropLast("/api".count))),
            outcome == .denied ? .init(name: "error", value: "access_denied") : .init(name: "code", value: "test-code"),
        ]
        return try #require(callback.url)
    }
}

let syncPath = "/api/sync/changes"

func sampleChanges() throws -> [JSONValue] {
    let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "ObiCoreTests/Fixtures/sync-sequence.json")
    let json = try JSONValue(data: Data(contentsOf: fixture))
    return try #require(json["steps"]?.arrayValues).map { try #require($0["changes"]) }
}

func reply(for changes: JSONValue, etag: String? = nil) throws -> StubReply {
    try StubReply(200, String(decoding: changes.encoded(), as: UTF8.self),
                  headers: etag.map { ["ETag": $0] } ?? [:])
}

func emptyReset(cursor: String = "epoch:1:full") -> StubReply {
    // 队列与授权测试只检查网络控制流，无须构造业务行。
    StubReply(200, """
        {"cursor":"\(cursor)","epoch":"epoch","version":1,"reset":true,
        "put":{"records":[],"sales":[],"shipments":[]},"drop":{"records":[],"sales":[],"shipments":[]},
        "settings":{},"modules":{},"audit":[],"service":{}}
        """)
}

func queued(_ path: String = "/api/records", _ json: String = "{}") -> PendingOperation {
    PendingOperation(path: path, body: Data(json.utf8), summary: "样本操作")
}

func formFields(_ request: StubRequest) throws -> [String: String] {
    let data = try #require(request.body)
    var parts = URLComponents()
    parts.percentEncodedQuery = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "+", with: "%20")
    return Dictionary(uniqueKeysWithValues: (parts.queryItems ?? []).compactMap { item in
        item.value.map { (item.name, $0) }
    })
}
