// 验证异步恢复共享模型与保留待发队列。
import Foundation
import ObiNetwork
@testable import ObiSync
import Testing

@MainActor @Test func asyncRestoreSharesOneModelAndPreservesQueue() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let tokens = InMemoryTokenStore()
    let server = StubServer { request in
        if request.url.path == syncPath { return emptyReset() }
        if request.url.path == "/api/records" { throw URLError(.notConnectedToInternet) }
        return nil
    }
    let initial = dir.session(server, tokens: tokens)
    #expect(await initial.restoreAsync() == nil)
    let saved = try await initial.signIn(address: server.origin, web: StubWeb())
    await saved.refresh()
    try await saved.enqueue(path: "/api/records", body: Data("{}".utf8), summary: "样本恢复队列")
    await saved.refresh()
    let taskCount = server.requests(to: syncPath).count
    let reopened = dir.session(server, tokens: tokens)
    let a = Task { @MainActor in await reopened.restoreAsync() }
    let b = Task { @MainActor in await reopened.restoreAsync() }
    let first = try #require(await a.value)
    let second = try #require(await b.value)
    #expect(first === second)
    #expect(first.snapshot == saved.snapshot)
    #expect(first.pending == saved.pending)
    #expect(server.requests(to: syncPath).count == taskCount)
    #expect(await reopened.restoreAsync() === first)
}
