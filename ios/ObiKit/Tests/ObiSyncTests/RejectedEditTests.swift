// 固定样本中已修订的副本，重试保留标识，人工重做只替换一次。
import Foundation
import ObiCore
@testable import ObiSync
import Testing

@MainActor @Test func rejectedCorrectionUsesNewIdentityOnlyAfterReview() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let reset = try #require(sampleChanges().first)
    let row = try #require(reset["put"]?["records"]?.arrayValues?.first { $0["revision"]?.intValue == 2 })
    let id = try #require(row["id"]?.stringValue)
    let path = "/api/records/correction"
    func correction(_ revision: Int) -> Data {
        Data(#"{"id":"\#(id)","revision":\#(revision),"catalogNumber":"ABC-123"}"#.utf8)
    }
    let first = PendingOperation(path: path, body: correction(1), summary: "更正")
    let server = StubServer { request in
        if request.url.path == syncPath { return try reply(for: reset) }
        guard request.url.path == path else { return nil }
        if request.body == first.body { return StubReply(409, #"{"error":"副本已变更"}"#) }
        return StubReply(200)
    }
    let model = try await dir.restore(server, pending: [first])
    await model.refresh()
    await model.retry(first.id)
    let rejected = try #require(model.pending.first)
    #expect(rejected.editRecordID == id)
    #expect(first.editRecordID == nil)
    await #expect(throws: (any Error).self) {
        try await model.redoRecordEdit(rejected, body: correction(3), summary: "过期")
    }
    #expect(try dir.read([PendingOperation].self, "outbox.json") == [rejected])
    try await model.redoRecordEdit(rejected, body: correction(2), summary: "更正")
    await model.refresh()
    await #expect(throws: (any Error).self) {
        try await model.redoRecordEdit(rejected, body: correction(2), summary: "重复保存")
    }
    let requests = server.requests(to: path)
    #expect(requests.map(\.body) == [first.body, first.body, correction(2)])
    let ids = requests.compactMap { $0.header("Idempotency-Key") }
    #expect(ids.prefix(2).allSatisfy { $0 == first.id.uuidString.lowercased() })
    #expect(Set(ids).count == 2)
    #expect(try dir.read([PendingOperation].self, "outbox.json").isEmpty)
}
