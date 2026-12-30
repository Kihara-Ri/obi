// 普通写入提示独立于待发队列；只在持久化成功后发布，不夸大远端确认。
import Foundation
import ObiNetwork
@testable import ObiSync
import Testing

@MainActor @Test func saleOperationNoticeSurvivesImmediateSync() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let server = StubServer { request in
        if request.url.path == syncPath { return emptyReset() }
        if request.method == "POST" { return StubReply(200, #"{"ok":true}"#) }
        return nil
    }
    let tokens = InMemoryTokenStore()
    let model = try await dir.restore(server, tokens: tokens)
    let id = UUID()
    try await model.enqueue(path: "/api/sales", body: Data("{}".utf8), summary: "卖出 · Sample Album", operationID: id)
    await model.refresh()
    #expect(model.pending.isEmpty)
    let notice = try #require(model.lastWriteNotice)
    #expect(notice.id == id)
    #expect(notice.summary == "卖出 · Sample Album")
    #expect(notice.undoUntil == nil)
    #expect(notice.presentationDelay == .milliseconds(650))
    let restored = try #require(dir.session(server, tokens: tokens).restore())
    #expect(restored.lastWriteNotice == nil)
}

@MainActor @Test func failedWriteDoesNotPublishNoticeAndUndoKeepsRealDeadline() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let server = StubServer { request in request.url.path == syncPath ? emptyReset() : nil }
    let model = try await dir.restore(server)
    do { try await model.enqueue(path: "/api/not-supported", body: Data(), summary: "失败操作") }
    catch {}
    #expect(model.lastWriteNotice == nil)
    let id = UUID()
    try await model.enqueue(path: "/api/records/metadata", body: Data("{}".utf8), summary: "编辑 · Sample Album", operationID: id, allowUndo: true)
    let event = try #require(model.lastWriteNotice)
    #expect(event.id == id)
    #expect(event.undoUntil == model.pending.first?.undoUntil)
    #expect(event.expiresAt == event.undoUntil)
    try await model.undo(id)
    #expect(model.pending.isEmpty)
    #expect(model.lastWriteNotice?.summary.hasPrefix("已撤销") == true)
    #expect(model.lastWriteNotice?.undoUntil == nil)
    await model.refresh()
}
