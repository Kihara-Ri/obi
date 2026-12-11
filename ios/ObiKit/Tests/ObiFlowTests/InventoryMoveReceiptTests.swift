// 用固定样本验证调回海外的服务端审计和版本边界，对照 web/src/forms/detail/FlowSection.tsx。
import Foundation
import ObiCore
import ObiFlow
import Testing

@Test func inventoryMoveUndoNeedsServerAuditAndExpectedRevision() throws {
    let fixture = try FlowFixture.load()
    let initial = try #require(fixture["initial"])
    let snapshot = try FlowFixture.snapshot(initial)
    let before = try #require(snapshot.records.map(Record.init).first { $0.status == .domestic })
    let id = try #require(before.id)
    let revision = try #require(before.revision)
    let receipt = InventoryMoveReceipt(destination: .overseas, ids: [id], snapshot: snapshot)
    #expect(!receipt.allowsUndo(in: snapshot))

    let event = JSONValue.object([.init("id", .string(id)), .init("before", before.json)])
    let audit = JSONValue.object([
        .init("id", .number("1")), .init("action", .string("to_overseas")),
        .init("data", .string(String(decoding: try event.encoded(), as: UTF8.self)))
    ])
    let statusChange = FlowFixture.replacing(before.json, "status", with: .string("overseas"))
    let moved = FlowFixture.replacing(statusChange, "revision", with: .number(String(revision + 1)))
    #expect(!receipt.allowsUndo(in: try afterMove(snapshot, record: moved, audit: [])))
    #expect(receipt.allowsUndo(in: try afterMove(snapshot, record: moved, audit: [audit])))
    let subsequentlyEdited = FlowFixture.replacing(moved, "revision", with: .number(String(revision + 2)))
    #expect(!receipt.allowsUndo(in: try afterMove(snapshot, record: subsequentlyEdited, audit: [audit])))
    #expect(try JSONValue(data: receipt.undo().body)["action"]?.stringValue == "undo_to_overseas")
}

@Test func listingRequestKeepsOriginalURLsAndRevisions() throws {
    let fixture = try FlowFixture.load()
    let snapshot = try FlowFixture.snapshot(try #require(fixture["initial"]))
    let records = Array(snapshot.records.map(Record.init).filter { $0.status == .overseas }.prefix(2))
    #expect(records.count == 2)
    let request = try FlowPayload.markListed(records: records, channel: "闲鱼")
    let body = try JSONValue(data: request.body)
    let entries = try #require(body["entries"]?.arrayValues)
    #expect(request.path == "/api/listing/details")
    #expect(body["mode"]?.stringValue == "list")
    #expect(entries.compactMap { $0["id"]?.stringValue } == records.compactMap(\.id))
    #expect(entries.compactMap { $0["revision"]?.intValue } == records.compactMap(\.revision))
    #expect(entries.allSatisfy { $0["channel"]?.stringValue == "闲鱼" })
    #expect(ListingChannels.suggestions(in: snapshot).contains("闲鱼"))
}

private func afterMove(_ previous: LedgerSnapshot, record: JSONValue, audit: [JSONValue]) throws -> LedgerSnapshot {
    let put: JSONValue = .object([.init("records", .array([record])),
                                 .init("shipments", .array([])), .init("sales", .array([]))])
    let drop: JSONValue = .object(LedgerTable.allCases.map { .init($0.rawValue, .array([])) })
    let json: JSONValue = .object([
        .init("cursor", .string("after")), .init("epoch", .string("test")),
        .init("version", .number("2")), .init("reset", .bool(false)),
        .init("put", put), .init("drop", drop), .init("audit", .array(audit)),
        .init("service", .object([])), .init("settings", previous.settings),
        .init("modules", previous.modules ?? .object([]))
    ])
    var updated = previous
    try updated.apply(SyncChanges(json: json))
    return updated
}
