// 离线账本在重启、重发和写入中断时保持与服务器样本相同的结果。
import Foundation
import ObiCore
import Testing
@testable import ObiLocal

@Test func restartPreservesServerReceiptsAndMergeOrder() async throws {
    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let data = try fixture(), clock = TestClock(0)
    let steps = try #require(data["steps"]?.arrayValues)
    var successful: [(URLRequest, Data)] = []
    do {
        let original = try ledger(data, clock: clock, folder: folder)
        for step in steps {
            clock.set(try #require(step["at"]?.intValue))
            let call = request(try #require(step["path"]?.stringValue),
                               body: step["body"]?.stringValue, key: step["key"]?.stringValue)
            let reply = try await original.respond(to: call)
            try #require(reply.statusCode == step["status"]?.intValue)
            if reply.statusCode == 200 { successful.append((call, reply.body)) }
        }
    }
    let reopened = try ledger(data, clock: clock, folder: folder)
    try #require(!successful.isEmpty)
    #expect(try await reopened.remaining() == successful.count)
    for (call, receipt) in successful {
        let replay = try await reopened.respond(to: call)
        #expect(replay.body == receipt)
    }
    #expect(try await reopened.remaining() == successful.count)
    let empty = JSONValue.object([])
    for (call, _) in successful {
        let step = try await reopened.nextMerge(settings: empty, modules: empty)
        guard case .send(let item) = step else { Issue.record("合并顺序发生变化"); return }
        #expect(item.key == call.value(forHTTPHeaderField: "Idempotency-Key"))
        #expect(item.path == call.url?.path)
        #expect(try await reopened.nextMerge(settings: empty, modules: empty) == step)
        try await reopened.finishMerge(item, reply: nil)
    }
    #expect(try await reopened.remaining() == 0)
    let key = try #require(successful.first?.0.value(forHTTPHeaderField: "Idempotency-Key"))
    #expect(try await reopened.reopen([key, key, "missing"]) == [key])
    #expect(try await reopened.remaining() == 1)
}

@Test func failedWriteRollsBackStateAuditAndReceipt() throws {
    enum Interrupted: Error { case stop }
    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try LocalStore(directory: folder, clock: TestClock(0).clock)
    let key = UUID().uuidString, path = "/api/modules", body = Data("{}".utf8)
    #expect(throws: Interrupted.self) {
        try store.write(key: key, path: path, body: body) {
            try store.setMeta("modules-v1", .object([]))
            try store.audit("modules", [:])
            throw Interrupted.stop
        }
    }
    #expect(try store.meta("modules-v1") == nil)
    #expect(try store.recentAudit().isEmpty)
    #expect(try store.receipt(key, path: path, body: body) == nil)
}
