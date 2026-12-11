// 用 URLProtocol 和模拟网页回调验证登录、重新授权、退出及本地修复。
import Foundation
import ObiNetwork
@testable import ObiSync
import Synchronization
import Testing

@MainActor @Test func signsInReusesRegistrationAndRevokesOnSignOut() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let tokens = InMemoryTokenStore()
    let server = StubServer { request in
        switch request.url.path {
        case syncPath: return emptyReset()
        case "/oauth/revoke": return StubReply(503)
        case "/api/records": throw URLError(.notConnectedToInternet)
        default: return nil
        }
    }
    let session = dir.session(server, tokens: tokens)
    #expect(session.restore() == nil)
    let model = try await session.signIn(address: server.origin, web: StubWeb())
    let client = try #require(model.apiClient)
    await model.refresh()
    let account = try #require(model.account)
    #expect(account.clientID == "ios-client")
    #expect(try dir.read(AccountInfo.self, "account.json") == account)
    #expect(try dir.read(DiscoveredServer.self, "server.json").origin == account.origin)
    #expect(model.snapshot.cursor == "epoch:1:full")
    #expect(server.requests(to: syncPath).first?.url.query == nil)
    let signup = try #require(server.requests(to: "/oauth/register").first)
    let registrationBody = try #require(signup.body)
    let registration = try #require(JSONSerialization.jsonObject(with: registrationBody) as? [String: Any])
    #expect(registration["client_name"] as? String == "Obi 测试")
    #expect(registration["redirect_uris"] as? [String] == ["io.github.example.obi:/oauth"])
    let form = try formFields(#require(server.requests(to: "/oauth/token").first))
    #expect(form["client_id"] == "ios-client")
    #expect(form["code"] == "test-code")
    #expect(form["resource"] == server.origin + "/api")
    #expect(form["code_verifier"]?.count ?? 0 >= 43)

    try await model.enqueue(path: "/api/records", body: Data("{}".utf8), summary: "样本操作")
    await model.refresh()
    #expect(model.pending.count == 1)
    await session.signOut(model)
    let revoked = try formFields(#require(server.requests(to: "/oauth/revoke").first))
    #expect(revoked["token"] == "stub-refresh")
    #expect(revoked["client_id"] == "ios-client")
    #expect(tokens.load(for: account.origin) == nil)
    #expect(session.restore() == nil)
    #expect(model.apiClient == nil)
    #expect(model.pending.isEmpty)
    for name in ["account.json", "server.json", "snapshot.json", "outbox.json"] {
        #expect(!FileManager.default.fileExists(atPath: dir.url.appending(path: name).path))
    }

    let reopened = dir.session(server, tokens: tokens)
    let second = try await reopened.signIn(address: server.origin + "/", web: StubWeb())
    #expect(second.apiClient != nil && second.apiClient !== client)
    await second.refresh()
    #expect(second.account?.clientID == account.clientID)
    #expect(server.requests(to: "/oauth/register").count == 1)
    #expect(server.requests(to: "/oauth/token").count == 2)
}

@MainActor @Test func cancellationAndDenialDoNotSaveCredentials() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let server = StubServer()
    let session = dir.session(server)
    await #expect(throws: SignInError.cancelled) {
        try await session.signIn(address: server.origin, web: StubWeb(outcome: .cancelled))
    }
    await #expect(throws: SignInError.denied) {
        try await session.signIn(address: server.origin, web: StubWeb(outcome: .denied))
    }
    #expect(session.restore() == nil)
    #expect(server.requests(to: "/oauth/register").count == 1)
    #expect(server.requests(to: "/oauth/token").isEmpty)
    #expect(server.requests(to: syncPath).isEmpty)
}

@MainActor @Test func reauthorizationRetainsLocalSnapshotAndQueuedIdentity() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let loginAgain = Mutex(false)
    let server = StubServer { request in
        switch request.url.path {
        case "/oauth/token" where loginAgain.withLock({ $0 }):
            return StubReply(200, """
                {"access_token":"new-access","expires_in":900,"token_type":"Bearer"}
                """)
        case syncPath:
            return emptyReset()
        case "/api/records":
            return request.header("Authorization") == "Bearer new-access" ? StubReply(200) : StubReply(401)
        default:
            return nil
        }
    }
    let session = dir.session(server)
    let model = try await session.signIn(address: server.origin, web: StubWeb())
    await model.refresh()
    let snapshot = model.snapshot
    let before = try #require(model.account)
    let oldClient = try #require(model.apiClient)
    try await model.enqueue(path: "/api/records", body: Data(#" {"date":null} "#.utf8), summary: "样本写入")
    await model.refresh()
    #expect(model.phase == .needsLogin)
    let entry = try #require(model.pending.first)
    #expect(try dir.read([PendingOperation].self, "outbox.json") == [entry])

    await #expect(throws: SignInError.cancelled) {
        try await session.reauthorize(model, web: StubWeb(outcome: .cancelled))
    }
    #expect(model.phase == .needsLogin)
    #expect(model.snapshot == snapshot)
    #expect(model.pending == [entry])
    #expect(model.account == before)
    #expect(model.apiClient === oldClient)
    #expect(try dir.read(AccountInfo.self, "account.json") == before)

    loginAgain.withLock { $0 = true }
    let started = Date()
    try await session.reauthorize(model, web: StubWeb())
    let client = try #require(model.apiClient)
    #expect(client !== oldClient)
    await #expect(throws: CancellationError.self) { try await oldClient.get("/api/records") }
    let renewed = try #require(model.account)
    #expect(renewed.signedInAt >= started)
    #expect(renewed.origin == before.origin && renewed.clientID == before.clientID)
    #expect(try dir.read(AccountInfo.self, "account.json") == renewed)
    await model.refresh()
    let writes = server.requests(to: "/api/records")
    #expect(writes.map { $0.header("Authorization") } == ["Bearer stub-access", "Bearer new-access"])
    #expect(writes.allSatisfy { $0.header("Idempotency-Key") == entry.id.uuidString.lowercased() && $0.body == entry.body })
    #expect(server.requests(to: syncPath).map(\.since) == [nil, "epoch:1:full"])
    #expect(server.requests(to: "/oauth/register").count == 1)
    #expect(model.pending.isEmpty)
    #expect(model.phase == .idle)
}

@MainActor @Test func damagedOutboxIsQuarantinedAndReportedAcrossRestarts() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let server = StubServer()
    let tokens = InMemoryTokenStore()
    _ = try await dir.restore(server, tokens: tokens)
    let corrupt = Data("[损坏".utf8)
    try corrupt.write(to: dir.url.appending(path: "outbox.json"))
    let model = try #require(dir.session(server, tokens: tokens).restore())
    let names = try FileManager.default.contentsOfDirectory(atPath: dir.url.path)
    let archived = try #require(names.first { $0.hasPrefix("outbox.corrupt-") && $0.hasSuffix(".json") })
    #expect(try Data(contentsOf: dir.url.appending(path: archived)) == corrupt)
    #expect(!names.contains("outbox.json"))
    #expect(model.phase == .failed(message: "待发队列已损坏，原文件保留为 \(archived)"))

    let session = dir.session(server, tokens: tokens)
    let reopened = try #require(session.restore())
    await reopened.refresh()
    #expect(reopened.phase == model.phase)
    #expect(server.requests(to: syncPath).isEmpty)
    await #expect(throws: SyncFailure.self) {
        try await reopened.enqueue(path: "/api/records", body: Data(), summary: "样本写入")
    }
    #expect(try Data(contentsOf: dir.url.appending(path: archived)) == corrupt)
    await session.signOut(reopened)
    #expect(session.restore() == nil)
    let retained = dir.url.appending(path: "quarantined-outbox").appending(path: archived)
    #expect(try Data(contentsOf: retained) == corrupt)
}

@MainActor @Test func damagedSnapshotIsDiscardedAndFetchedInFull() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let server = StubServer { $0.url.path == syncPath ? emptyReset() : nil }
    let tokens = InMemoryTokenStore()
    _ = try await dir.restore(server, tokens: tokens)
    let path = dir.url.appending(path: "snapshot.json")
    try Data("}".utf8).write(to: path)
    let model = try #require(dir.session(server, tokens: tokens).restore())
    #expect(model.snapshot.cursor == nil)
    #expect(!FileManager.default.fileExists(atPath: path.path))
    await model.refresh()
    #expect(model.snapshot.cursor == "epoch:1:full")
    #expect(server.requests(to: syncPath).first?.url.query == nil)
}
