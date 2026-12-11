// 用固定样本入库与委托契约验证两次冷启动和没有副本 ID 的占位回执。
import Foundation
import ObiCore
import ObiNetwork
@testable import ObiSync
import Synchronization
import Testing

private struct Intake {
    let record: Data
    let link: PendingReservationLink
    let linkBody: Data
    let receipt: String
    let recordID: String

    init() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "ObiReserveTests/Fixtures/reservations.json")
        let cases = try #require(JSONValue(data: Data(contentsOf: url))["cases"]?.arrayValues)
        let save = try #require(cases.first { $0["name"]?.stringValue == "take_draft" })
        let payload = try #require(save["request"]?.stringValue)
        let fields = try #require(JSONValue(data: Data(payload.utf8)).objectMembers)
        record = try JSONValue.object(fields.filter { $0.key != "purchaseDraft" }).encoded()
        let response = try #require(save["body"])
        receipt = String(decoding: try response.encoded(), as: UTF8.self)
        recordID = try #require(response["ids"]?[0]?.stringValue)
        let found = try #require(cases.first { $0["name"]?.stringValue == "found_without_copy" })
        let body = try #require(found["request"]?.stringValue)
        linkBody = Data(body.utf8)
        link = .selected(body: linkBody, summary: "委托关联")
    }
}

@MainActor @Test func reservationHandoffSurvivesLostReceiptsAcrossBothColdStarts() async throws {
    let sample = try Intake()
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let stage = Mutex(0)
    let server = StubServer { request in
        switch request.url.path {
        case "/api/records":
            guard stage.withLock({ $0 }) > 0 else { throw URLError(.networkConnectionLost) }
            return StubReply(200, sample.receipt, headers: ["Idempotent-Replay": "true"])
        case "/api/reservations":
            guard stage.withLock({ $0 }) > 1 else { throw URLError(.networkConnectionLost) }
            return StubReply(200, #"{"ok":true}"#, headers: ["Idempotent-Replay": "true"])
        case syncPath: return emptyReset()
        default: return nil
        }
    }
    let tokens = InMemoryTokenStore()
    let model = try await dir.restore(server, tokens: tokens)
    try await model.enqueue(path: "/api/records", body: sample.record, summary: "入库", reservationLink: sample.link)
    await model.refresh()
    let source = try #require(model.pending.first)
    #expect(source.reservationLink == sample.link)

    stage.withLock { $0 = 1 }
    let restart = try #require(dir.session(server, tokens: tokens).restore())
    await restart.refresh()
    let waiting = try #require(restart.pending.first)
    #expect(restart.pending.count == 1)
    #expect(waiting.id != source.id)
    #expect(waiting.path == "/api/reservations")
    #expect(try JSONValue(data: waiting.body)["recordId"]?.stringValue == sample.recordID)
    #expect(try JSONValue(data: waiting.body)["itemId"] == JSONValue(data: sample.linkBody)["itemId"])
    #expect(try JSONValue(data: waiting.body)["expectedRevision"] == JSONValue(data: sample.linkBody)["expectedRevision"])

    stage.withLock { $0 = 2 }
    let final = try #require(dir.session(server, tokens: tokens).restore())
    await final.refresh()
    #expect(final.pending.isEmpty)
    for op in [source, waiting] {
        let requests = server.requests(to: op.path)
        #expect(requests.count == 2)
        #expect(requests.allSatisfy { $0.body == op.body && $0.header("Idempotency-Key") == op.id.uuidString.lowercased() })
    }
}

@MainActor @Test func missingCreationIDLeavesAnExplicitNoticeWithoutResendingThePurchase() async throws {
    let sample = try Intake()
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let server = StubServer { request in
        switch request.url.path {
        case "/api/records": return StubReply(200, #"{"ok":true,"replayed":true}"#, headers: ["Idempotent-Replay": "true"])
        case syncPath: return emptyReset()
        default: return nil
        }
    }
    let tokens = InMemoryTokenStore()
    let model = try await dir.restore(server, tokens: tokens)
    try await model.enqueue(path: "/api/records", body: sample.record, summary: "入库", reservationLink: sample.link)
    await model.refresh()
    let restart = try #require(dir.session(server, tokens: tokens).restore())
    let notice = try #require(restart.pending.first)
    #expect(notice.state == .missingRecordID)
    #expect(restart.pendingNewRecords.isEmpty)
    await restart.retry(notice.id)
    #expect(server.requests(to: "/api/records").count == 1)
    #expect(server.requests(to: "/api/reservations").isEmpty)
    await restart.discard(notice.id)
    #expect(restart.pending.isEmpty)
}

@MainActor @Test(arguments: [true, false])
func ordinaryIntakeWaitsForExplicitDecisionAfterRelaunch(confirm: Bool) async throws {
    let sample = try Intake()
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let server = StubServer { request in
        switch request.url.path {
        case "/api/records": return StubReply(200, sample.receipt)
        case "/api/reservations": return StubReply(200)
        case syncPath: return emptyReset()
        default: return nil
        }
    }
    let tokens = InMemoryTokenStore()
    let first = try await dir.restore(server, tokens: tokens)
    try await first.enqueue(path: "/api/records", body: sample.record, summary: "入库", reservationLink: .suggestion)
    await first.refresh()
    let restored = try #require(dir.session(server, tokens: tokens).restore())
    let pending = try #require(restored.pending.first)
    #expect(pending.state == .awaitingReservationMatch(sample.recordID))
    #expect(pending.body.isEmpty)
    #expect(restored.pendingNewRecords.isEmpty)
    #expect(server.requests(to: "/api/reservations").isEmpty)
    if confirm {
        let target = sample.link.operation(for: sample.recordID, after: pending)
        try await restored.confirmRecordMatch(pending.id, linkBody: sample.linkBody, summary: target.summary)
        await restored.refresh()
        #expect(server.requests(to: "/api/reservations").map(\.body) == [target.body])
    } else {
        await restored.discard(pending.id)
        #expect(server.requests(to: "/api/reservations").isEmpty)
    }
    #expect(restored.pending.isEmpty)
    #expect(server.requests(to: "/api/records").count == 1)
}
