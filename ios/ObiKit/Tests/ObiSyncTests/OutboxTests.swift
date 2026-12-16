// 验证待发队列落盘、按序重发、失败分类、重试和放弃。
import Foundation
import ObiNetwork
@testable import ObiSync
import Synchronization
import Testing

@MainActor @Test func offlineEnqueueRestoresBytesAndOrder() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let offline = Mutex(true)
    let server = StubServer { request in
        if request.url.path == syncPath { return emptyReset() }
        if request.method == "POST" {
            if offline.withLock({ $0 }) { throw URLError(.notConnectedToInternet) }
            return StubReply(200, #"{"ok":true}"#, headers: ["Idempotent-Replay": "true"])
        }
        return nil
    }
    let tokens = InMemoryTokenStore()
    let model = try await dir.restore(server, tokens: tokens)
    let first = Data(#" { "z": 1, "a": "样本" } "#.utf8)
    let second = Data(#"{"n":"10.00"}"#.utf8)
    try await model.enqueue(path: "/api/records", body: first, summary: "一")
    try await model.enqueue(path: "/api/sales", body: second, summary: "二")
    await model.refresh()
    #expect(model.phase == .offline)
    #expect(server.requests(to: "/api/sales").isEmpty)
    #expect(server.requests(to: syncPath).isEmpty)
    let saved = try dir.read([PendingOperation].self, "outbox.json")
    #expect(saved == model.pending)
    #expect(saved.map(\.body) == [first, second])

    let reopen = dir.session(server, tokens: tokens)
    let restored = try #require(reopen.restore())
    #expect(restored.pending == saved)
    let earlier = server.requests().count
    offline.withLock { $0 = false }
    await restored.refresh()
    let requests = Array(server.requests().dropFirst(earlier))
    #expect(requests.map(\.url.path) == ["/api/records", "/api/sales", syncPath])
    #expect(requests.prefix(2).map(\.body) == [first, second])
    #expect(requests.prefix(2).map { $0.header("Idempotency-Key") } == saved.map { $0.id.uuidString.lowercased() })
    #expect(restored.pending.isEmpty)
    #expect(try dir.read([PendingOperation].self, "outbox.json").isEmpty)
    #expect(restored.phase == .idle)
}

@MainActor @Test func rejectedWritesContinueAndRetryUsesOriginalIdentity() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let reject = Mutex(true)
    let server = StubServer { request in
        if request.url.path == syncPath { return emptyReset() }
        if request.url.path == "/api/records", reject.withLock({ $0 }) {
            return StubReply(400, #"{"error":"需要填写日期"}"#)
        }
        if request.url.path == "/api/records/metadata" {
            return StubReply(409, #"{"error":"副本已更新"}"#)
        }
        if request.method == "POST" { return StubReply(200) }
        return nil
    }
    let first = queued("/api/records", #" {"date":null} "#)
    let conflict = queued("/api/records/metadata")
    let next = queued("/api/sales")
    let model = try await dir.restore(server, pending: [first, conflict, next])
    await model.refresh()
    #expect(model.pending.map(\.state) == [
        .needsAttention(status: 400, message: "需要填写日期"),
        .needsAttention(status: 409, message: "副本已更新"),
    ])
    #expect(server.requests(to: next.path).count == 1)
    #expect(model.phase == .idle)
    #expect(try dir.read([PendingOperation].self, "outbox.json") == model.pending)

    reject.withLock { $0 = false }
    await model.retry(first.id)
    let attempts = server.requests(to: first.path)
    #expect(attempts.count == 2)
    #expect(attempts.allSatisfy { $0.body == first.body && $0.header("Idempotency-Key") == first.id.uuidString.lowercased() })
    #expect(model.pending.map(\.id) == [conflict.id])
    await model.discard(conflict.id)
    #expect(try dir.read([PendingOperation].self, "outbox.json").isEmpty)
}

@MainActor @Test func temporaryConflictPausesAndReplaysInOrder() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let busy = Mutex(true)
    let server = StubServer { request in
        if request.url.path == syncPath { return emptyReset() }
        if request.url.path == "/api/records", busy.withLock({ $0 }) {
            return StubReply(409, #"{"error":"同一操作正在处理"}"#)
        }
        if request.method == "POST" { return StubReply(200) }
        return nil
    }
    let entries = [queued(), queued("/api/sales")]
    let model = try await dir.restore(server, pending: entries)
    await model.refresh()
    #expect(model.pending == entries)
    #expect(model.phase == .failed(message: "同一操作正在处理"))
    #expect(server.requests(to: "/api/sales").isEmpty)
    #expect(server.requests(to: syncPath).isEmpty)
    busy.withLock { $0 = false }
    await model.refresh()
    #expect(model.pending.isEmpty)
    #expect(server.requests(to: "/api/records").map { $0.header("Idempotency-Key") } ==
        Array(repeating: entries[0].id.uuidString.lowercased(), count: 2))
    #expect(server.requests(to: "/api/sales").count == 1)
}

@MainActor @Test func serverErrorStopsWritesAndStillReconcilesSnapshot() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let server = StubServer { request in
        switch request.url.path {
        case "/api/records": return StubReply(500, #"{"error":"操作跨越多个账本事务，请同步账本后核对"}"#)
        case syncPath: return emptyReset()
        default: return nil
        }
    }
    let entries = [queued(), queued("/api/sales")]
    let model = try await dir.restore(server, pending: entries)
    await model.refresh()
    #expect(model.phase == .failed(message: "操作跨越多个账本事务，请同步账本后核对"))
    #expect(model.pending == entries)
    #expect(server.requests(to: "/api/sales").isEmpty)
    #expect(server.requests(to: syncPath).count == 1)
    #expect(model.snapshot.cursor == "epoch:1:full")
}

@MainActor @Test func rejectsUnsupportedPathWithoutWritingOutbox() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let server = StubServer()
    let model = try await dir.restore(server)
    await #expect(throws: APIError.invalidAPIPath) {
        try await model.enqueue(path: "/api/photos/stage", body: Data(), summary: "不受支持的路径")
    }
    #expect(model.pending.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: dir.url.appending(path: "outbox.json").path))
}

@Test func supportedWritePathsMatchTheServer() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let python = try String(contentsOf: root.appending(path: "server/idempotency.py"), encoding: .utf8)
    let block = try #require(python.firstMatch(of: /(?s)SUPPORTED\s*=\s*frozenset\(\{(.*?)\}\)/))
    let paths = Set(block.1.matches(of: /['"](\/api\/[^'"]+)['"]/).map { String($0.1) })
    #expect(paths == IdempotentWrites.supported)
}

// 已有快照但钥匙串无凭据时，编辑仍需落盘，重新授权前不能发往服务器。
@MainActor @Test func metadataEditWhileSignedOutSurvivesRelaunch() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let initial = try #require(sampleChanges().first)
    let server = StubServer { request in
        if request.url.path == syncPath { return try reply(for: initial) }
        return nil
    }
    let original = try await dir.restore(server)
    await original.refresh()
    let row = try #require(original.snapshot.records.first)
    let id = try #require(row["id"]?.stringValue)
    let revision = try #require(row["revision"]?.intValue)
    let path = "/api/records/metadata"
    let body = try JSONSerialization.data(withJSONObject: [
        "id": id, "revision": revision, "note": "真机66",
    ] as [String: Any])

    let model = try #require(dir.session(server).restore())
    await model.refresh()
    #expect(model.phase == .needsLogin)
    try await model.enqueue(path: path, body: body, summary: "编辑专辑")
    await model.refresh()
    let saved = try dir.read([PendingOperation].self, "outbox.json")
    #expect(saved.map(\.body) == [body])
    #expect(saved.first?.state == .waiting)
    #expect(model.pending == saved)
    let reopened = try #require(dir.session(server).restore())
    #expect(reopened.pending == saved)
    #expect(reopened.snapshot == original.snapshot)
    #expect(server.requests(to: path).isEmpty)
}
