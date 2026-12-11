// 用服务器固定样本验证同步拉取、落盘、完整回退及合并并发刷新。
import Foundation
import ObiCore
import ObiNetwork
@testable import ObiSync
import Synchronization
import Testing

@MainActor @Test func fullIncrementalAndConditionalRequestsRestoreTheSameSnapshot() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let changes = try sampleChanges()
    let initial = changes[0]
    let delta = changes[1]
    let deltaCursor = try #require(delta["cursor"]?.stringValue)
    let noRows = JSONValue.object(LedgerTable.allCases.map { .init($0.rawValue, .array([])) })
    let current = JSONValue.object(try #require(delta.objectMembers).map {
        $0.key == "put" ? .init("put", noRows) : $0
    })
    let call = Mutex(0)
    let server = StubServer { request in
        guard request.url.path == syncPath else { return nil }
        switch call.withLock({ $0 += 1; return $0 }) {
        case 1: return try reply(for: initial, etag: #""full""#)
        case 2: return try reply(for: delta, etag: #""delta""#)
        case 3: return try reply(for: current, etag: #""current""#)
        default: return StubReply(304, headers: ["ETag": #""current""#])
        }
    }
    let tokens = InMemoryTokenStore()
    let model = try await dir.restore(server, tokens: tokens)
    await model.refresh()
    #expect(model.snapshot.cursor == initial["cursor"]?.stringValue)
    await model.refresh()
    let snapshot = model.snapshot
    #expect(snapshot.cursor == deltaCursor)
    await model.refresh()
    let synced = try #require(model.lastSynced)
    await model.refresh()
    #expect(model.snapshot == snapshot)
    #expect(model.lastSynced == synced)
    #expect(model.phase == .idle)

    let requests = server.requests(to: syncPath)
    #expect(requests.map(\.since) == [nil, initial["cursor"]?.stringValue, deltaCursor, deltaCursor])
    #expect(requests.map { $0.header("If-None-Match") } == [nil, nil, nil, #""current""#])
    let restored = try #require(dir.session(server, tokens: tokens).restore())
    #expect(restored.snapshot == snapshot)
    #expect(restored.snapshot.cursor == deltaCursor)
    #expect(restored.lastSynced != nil)
    #expect(requests.count == server.requests(to: syncPath).count)
}

@MainActor @Test(arguments: [true, false])
func invalidIncrementUsesOneFullRetry(acceptFull: Bool) async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let initial = try sampleChanges()[0]
    let invalidDelta = """
        {"cursor":"epoch:2:bad","epoch":"epoch","version":2,"reset":false,
        "put":{"records":[],"sales":[],"shipments":[]},"drop":{"records":[],"sales":[],"shipments":[]},
        "order":{"records":["unknown-row"]},"settings":{},"modules":{},"audit":[],"service":{}}
        """
    let count = Mutex(0)
    let server = StubServer { request in
        guard request.url.path == syncPath else { return nil }
        switch count.withLock({ $0 += 1; return $0 }) {
        case 1: return try reply(for: initial)
        case 2: return StubReply(200, invalidDelta)
        default: return acceptFull ? emptyReset() : StubReply(200, invalidDelta)
        }
    }
    let model = try await dir.restore(server)
    await model.refresh()
    let savedBeforeRetry = model.snapshot
    await model.refresh()
    let calls = server.requests(to: syncPath)
    #expect(calls.count == 3)
    #expect(calls.map { $0.url.query != nil } == [false, true, false])
    #expect(calls.last?.header("If-None-Match") == nil)
    if acceptFull {
        #expect(model.phase == .idle)
        #expect(model.snapshot.cursor == "epoch:1:full")
    } else {
        #expect(model.phase == .failed(message: "整份同步失败：服务器响应格式无效"))
        #expect(model.snapshot == savedBeforeRetry)
    }
    #expect(try dir.read(LedgerSnapshot.self, "snapshot.json") == model.snapshot)
}

@MainActor @Test func placeholderReplayForcesFullPullEvenAfterRelaunch() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let tokens = InMemoryTokenStore()
    let initial = try sampleChanges()[0]
    let count = Mutex(0)
    let server = StubServer { request in
        switch request.url.path {
        case "/api/records":
            return StubReply(200, #"{"ok":true,"replayed":true}"#, headers: ["Idempotent-Replay": "true"])
        case syncPath:
            switch count.withLock({ $0 += 1; return $0 }) {
            case 1: return try reply(for: initial)
            case 2: throw URLError(.timedOut)
            default: return emptyReset()
            }
        default: return nil
        }
    }
    let model = try await dir.restore(server, tokens: tokens)
    await model.refresh()
    try await model.enqueue(path: "/api/records", body: Data("{}".utf8), summary: "样本操作")
    await model.refresh()
    #expect(model.phase == .offline)
    #expect(model.pending.isEmpty)
    #expect(model.snapshot.cursor == initial["cursor"]?.stringValue)

    let restored = try #require(dir.session(server, tokens: tokens).restore())
    await restored.refresh()
    #expect(restored.phase == .idle)
    #expect(restored.snapshot.cursor == "epoch:1:full")
    #expect(server.requests(to: "/api/records").count == 1)
    #expect(server.requests(to: syncPath).map { $0.url.query } == [nil, nil, nil])
    #expect(!FileManager.default.fileExists(atPath: dir.url.appending(path: "full-sync.json").path))
}

@MainActor @Test func overlappingRefreshCallsUseOneRound() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let started = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    let server = StubServer { request in
        guard request.url.path == syncPath else { return nil }
        started.signal()
        guard release.wait(timeout: .now() + 5) == .success else { throw URLError(.timedOut) }
        return emptyReset()
    }
    let model = try await dir.restore(server)
    let first = Task { await model.refresh() }
    let firstStarted = await withCheckedContinuation { continuation in
        DispatchQueue.global().async {
            continuation.resume(returning: started.wait(timeout: .now() + 5) == .success)
        }
    }
    #expect(firstStarted)
    var second: Task<Void, Never>?
    await withCheckedContinuation { (called: CheckedContinuation<Void, Never>) in
        second = Task { @MainActor in
            called.resume()
            await model.refresh()
        }
    }
    release.signal()
    await first.value
    await second?.value
    #expect(server.requests(to: syncPath).count == 1)
    #expect(model.phase == .idle)
}

@MainActor @Test func enqueueDuringPullReturnsBeforeNetworkAndSchedulesAnotherRound() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let started = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    let first = Mutex(true)
    let server = StubServer { request in
        if request.url.path == "/api/records" { return StubReply(200) }
        guard request.url.path == syncPath else { return nil }
        let blocked = first.withLock { flag in
            defer { flag = false }
            return flag
        }
        if blocked {
            started.signal()
            guard release.wait(timeout: .now() + 5) == .success else { throw URLError(.timedOut) }
        }
        return emptyReset()
    }
    let model = try await dir.restore(server)
    let refresh = Task { await model.refresh() }
    let firstStarted = await withCheckedContinuation { continuation in
        DispatchQueue.global().async {
            continuation.resume(returning: started.wait(timeout: .now() + 5) == .success)
        }
    }
    #expect(firstStarted)
    try await model.enqueue(path: "/api/records", body: Data("{}".utf8), summary: "拉取期间入队")
    #expect(model.pending.count == 1)
    #expect(try dir.read([PendingOperation].self, "outbox.json") == model.pending)
    #expect(server.requests(to: "/api/records").isEmpty)
    release.signal()
    await refresh.value
    #expect(server.requests().suffix(3).map(\.url.path) == [syncPath, "/api/records", syncPath])
    #expect(model.pending.isEmpty)
}
