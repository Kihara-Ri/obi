// 验证增量拼装、整份状态替换、失败原子性和 Codable 持久化。
import Foundation
import ObiCore
import Testing

@Test func applyMatchesHandwrittenServerStatesFieldForField() throws {
    let url = try #require(Bundle.module.url(
        forResource: "handmade-sync-sequence", withExtension: "json", subdirectory: "Fixtures"
    ))
    let sequence = try JSONValue(data: Data(contentsOf: url))
    let steps = try #require(sequence.arrayValues)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    var snapshot = LedgerSnapshot()
    #expect(snapshot.cursor == nil)

    for step in steps {
        let wire = try #require(step["changes"])
        let changes = try SyncChanges(data: wire.encoded())
        let expected = try #require(step["expected"])
        #expect(changes.epoch == wire["epoch"]?.stringValue)
        #expect(changes.version == wire["version"]?.intValue)
        try snapshot.apply(changes)

        for table in LedgerTable.allCases {
            #expect(snapshot.rows(in: table) == expected[table.rawValue]?.arrayValues)
        }
        #expect(snapshot.settings == expected["settings"])
        #expect(snapshot.modules == expected["modules"])
        #expect(snapshot.audit == expected["audit"]?.arrayValues)
        #expect(snapshot.rateService == expected["rateService"])
        #expect(snapshot.service == expected["service"])
        #expect(snapshot.cursor == expected["cursor"]?.stringValue)

        let persisted = try encoder.encode(snapshot)
        let restored = try JSONDecoder().decode(LedgerSnapshot.self, from: persisted)
        #expect(restored == snapshot)
        #expect(try encoder.encode(restored) == persisted)
        snapshot = restored
    }
}

@Test func applySettingsOnlyAndEmptyIncrementAtSameCursor() throws {
    var snapshot = LedgerSnapshot()
    try snapshot.apply(changes(reset: true, records: [row("a")], rateService: .object([JSONMember("days", .number("7"))])))
    let before = snapshot
    let settings = JSONValue.object([JSONMember("view", .string("list"))])
    let settingsOnly = try changes(settings: settings, rateService: before.rateService)
    try snapshot.apply(settingsOnly)
    #expect(snapshot.settings == settings)
    #expect(snapshot.records == before.records)
    #expect(snapshot.sales == before.sales)
    #expect(snapshot.shipments == before.shipments)
    #expect(snapshot.modules == before.modules)
    #expect(snapshot.audit == before.audit)
    #expect(snapshot.rateService == before.rateService)
    #expect(snapshot.service == before.service)
    #expect(snapshot.cursor == before.cursor)

    let updated = snapshot
    try snapshot.apply(settingsOnly)
    #expect(snapshot == updated)

    try snapshot.apply(changes(settings: settings))
    #expect(snapshot.rateService == nil)
    #expect(snapshot.cursor == updated.cursor)
}

@Test func applyRejectsInvalidIDsAndOrderWithoutChangingAnyField() throws {
    var snapshot = LedgerSnapshot()
    try snapshot.apply(changes(reset: true, records: [row("a"), row("b")], shipments: [row("p")]))
    let before = snapshot
    let replacement = JSONValue.object([JSONMember("id", .string("a")), JSONMember("cost", .string("10.00"))])

    #expect(throws: LedgerSyncError.invalidRowID(table: .shipments, index: 0)) {
        try snapshot.apply(changes(records: [replacement], shipments: [.object([])], cursor: "new"))
    }
    #expect(snapshot == before)
    #expect(throws: LedgerSyncError.invalidRowID(table: .records, index: 0)) {
        try snapshot.apply(changes(reset: true, records: [.object([JSONMember("id", .number("1"))])]))
    }
    #expect(snapshot == before)
    #expect(throws: LedgerSyncError.invalidRowID(table: .records, index: 0)) {
        try snapshot.apply(changes(records: [row("")]))
    }
    #expect(snapshot == before)
    #expect(throws: LedgerSyncError.duplicateRowID(table: .records, id: "a")) {
        try snapshot.apply(changes(records: [row("a"), row("a")]))
    }
    #expect(snapshot == before)
    #expect(throws: LedgerSyncError.unknownOrRepeatedOrderID(table: .shipments, id: "unknown")) {
        try snapshot.apply(changes(records: [replacement], shipmentOrder: ["unknown"], cursor: "new"))
    }
    #expect(snapshot == before)
    #expect(throws: LedgerSyncError.unknownOrRepeatedOrderID(table: .records, id: "a")) {
        try snapshot.apply(changes(recordOrder: ["a", "a"]))
    }
    #expect(snapshot == before)
    #expect(throws: LedgerSyncError.incompleteOrder(table: .records)) {
        try snapshot.apply(changes(recordOrder: ["a"]))
    }
    #expect(snapshot == before)
}

@Test func syncEnvelopeRequiresKnownTablesAndTypedIDs() throws {
    let invalidTable = #"{"epoch":"e","version":1,"cursor":"opaque","reset":true,"put":{"records":[],"sales":[]},"drop":{"records":[],"sales":[],"shipments":[]},"settings":{},"modules":{},"audit":[],"service":{}}"#
    #expect(throws: SyncChangesError.invalidField("put.shipments")) {
        try SyncChanges(data: Data(invalidTable.utf8))
    }
    let invalidOrder = #"{"epoch":"e","version":1,"cursor":"opaque","reset":false,"put":{"records":[],"sales":[],"shipments":[]},"drop":{"records":[],"sales":[],"shipments":[]},"order":{"records":[3]},"settings":{},"modules":{},"audit":[],"service":{}}"#
    #expect(throws: SyncChangesError.invalidField("order.records")) {
        try SyncChanges(data: Data(invalidOrder.utf8))
    }
}

@Test func rowIDsAreComparedAsOpaqueText() throws {
    let composed = "\u{e9}"
    let decomposed = "e\u{301}"
    let first = row(composed)
    let second = row(decomposed)
    var snapshot = LedgerSnapshot()
    try snapshot.apply(changes(reset: true, records: [first, second]))
    try snapshot.apply(changes(recordOrder: [decomposed, composed]))
    #expect(snapshot.records == [second, first])
}

private func row(_ id: String) -> JSONValue {
    .object([JSONMember("id", .string(id))])
}

private func changes(
    reset: Bool = false,
    records: [JSONValue] = [],
    shipments: [JSONValue] = [],
    recordOrder: [String]? = nil,
    shipmentOrder: [String]? = nil,
    settings: JSONValue = .object([]),
    rateService: JSONValue? = nil,
    cursor: String = "opaque"
) throws -> SyncChanges {
    var order: [JSONMember] = []
    if let recordOrder { order.append(JSONMember("records", .array(recordOrder.map(JSONValue.string)))) }
    if let shipmentOrder { order.append(JSONMember("shipments", .array(shipmentOrder.map(JSONValue.string)))) }
    var body = [
        JSONMember("cursor", .string(cursor)),
        JSONMember("epoch", .string("epoch")),
        JSONMember("version", .number("1")),
        JSONMember("reset", .bool(reset)),
        JSONMember("put", .object([
            JSONMember("records", .array(records)), JSONMember("sales", .array([])),
            JSONMember("shipments", .array(shipments)),
        ])),
        JSONMember("drop", .object(LedgerTable.allCases.map { JSONMember($0.rawValue, .array([])) })),
        JSONMember("order", .object(order)),
        JSONMember("settings", settings),
        JSONMember("modules", .object([])),
        JSONMember("audit", .array([])),
        JSONMember("service", .object([])),
    ]
    if let rateService { body.append(JSONMember("rateService", rateService)) }
    return try SyncChanges(json: .object(body))
}
