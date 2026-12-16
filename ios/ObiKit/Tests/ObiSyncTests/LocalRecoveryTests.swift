// 同一待发操作的撤销和投递互斥，重新打开账本后仍遵守截止时间。
import Foundation
import ObiNetwork
@testable import ObiSync
import Testing

@MainActor @Test func undoBeforeSendSurvivesRestart() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let server = StubServer { request in request.url.path == syncPath ? emptyReset() : nil }
    var operation = queued()
    operation.undoUntil = Date().addingTimeInterval(8)
    let model = try await dir.restore(server, pending: [operation])
    // 即使机器繁忙导致撤销超时，也要先等刷新退出，再让 StubServer 释放 URLSession。
    defer { withExtendedLifetime(server) {} }
    let refresh = Task { await model.refresh() }
    do {
        try await Task.sleep(for: .milliseconds(30))
        try await model.undo(operation.id)
    } catch {
        await refresh.value
        throw error
    }
    await refresh.value
    #expect(model.pending.isEmpty)
    #expect(server.requests(to: operation.path).isEmpty)
    #expect(try dir.read([PendingOperation].self, "outbox.json").isEmpty)
}

@MainActor @Test func expiredUndoCannotRecallUncertainUpload() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let server = StubServer { request in
        if request.method == "POST" { throw URLError(.timedOut) }
        return nil
    }
    var operation = queued()
    operation.undoUntil = .distantPast
    let model = try await dir.restore(server, pending: [operation])
    await model.refresh()
    #expect(model.hasUploads)
    #expect(model.pending.first?.undoUntil == nil)
    await #expect(throws: SyncFailure.self) { try await model.undo(operation.id) }
    #expect(server.requests(to: operation.path).count == 1)
    #expect(model.pending.first?.id == operation.id)
}

@MainActor @Test func draftIsolationAndRemoval() async throws {
    let dir = TestDirectory(), other = TestDirectory()
    defer { dir.cleanUp(); other.cleanUp() }
    let server = StubServer { _ in nil }
    let tokens = InMemoryTokenStore()
    let model = try await dir.restore(server, tokens: tokens)
    let sibling = try await other.restore(server)
    try await model.saveDraft("未完成", key: "copy/1")
    let reopened = try #require(dir.session(server, tokens: tokens).restore())
    #expect(try await reopened.loadDraft(String.self, key: "copy/1") == "未完成")
    #expect(try await sibling.loadDraft(String.self, key: "copy/1") == nil)
    #expect(try await reopened.loadDraft(String.self, key: "copy/2") == nil)
    try await reopened.saveDraft(nil as String?, key: "copy/1")
    #expect(try await reopened.loadDraft(String.self, key: "copy/1") == nil)
}

@MainActor @Test func foregroundAndBackgroundShareOneDeliveryAfterGrace() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let server = StubServer { request in
        if request.url.path == syncPath { return emptyReset() }
        if request.method == "POST" { return StubReply(200) }
        return nil
    }
    var held = queued("/api/records/metadata")
    held.undoUntil = Date().addingTimeInterval(0.4)
    let model = try await dir.restore(server, pending: [held])
    let foreground = Task { await model.refresh() }
    await model.refresh()
    await foreground.value
    let posts = server.requests(to: held.path)
    #expect(posts.count == 1)
    #expect(posts.first?.header("Idempotency-Key") == held.id.uuidString.lowercased())
    #expect(posts.first?.body == held.body)
    #expect(model.pending.isEmpty)
    #expect(!model.hasUploads)
    #expect(model.lastSynced != nil)
}

@MainActor @Test func signOutClearsDraftAndBlocksLateSave() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let server = StubServer { _ in nil }
    let tokens = InMemoryTokenStore()
    _ = try await dir.restore(server, tokens: tokens)
    let session = dir.session(server, tokens: tokens)
    let model = try #require(session.restore())
    try await model.saveDraft("未完成", key: "add")
    await session.signOut(model)
    #expect(!FileManager.default.fileExists(atPath: dir.url.appending(path: "entry-drafts").path))
    await #expect(throws: APIError.self) { try await model.saveDraft("旧输入", key: "add") }
}
