// 服务器补上包裹的汇率不算用户改动，离线编辑照常并入，版本号与分摊费用跟着换（D-074）。
import Foundation
import ObiCore
import Testing
@testable import ObiLocal

private struct Parcel {
    let phone: LocalLedger, folder: URL, waiting: LedgerSnapshot, settled: LedgerSnapshot
    var record: JSONValue { waiting.records[0] }
    var recordID: String { record["id"]!.stringValue! }
    var parcelID: String { waiting.shipments[0]["id"]!.stringValue! }

    /// 断开时等着汇率的包裹，以及服务器补价后的样子。服务器补价会推进包裹内副本的版本号。
    static func make() async throws -> Parcel {
        let folder = temporaryFolder(), host = folder.appending(path: "host"), day = 1_797_076_800   // 2026-12-12，早于发货日
        let clock = TestClock(day).clock
        var ledger = try LocalLedger(directory: host, clock: clock) { _, _ in throw URLError(.notConnectedToInternet) }
        func write(_ path: String, _ body: String) async throws -> JSONValue {
            let reply = try await ledger.respond(to: request(path, body: body, key: UUID().uuidString.lowercased()))
            try #require(reply.statusCode == 200, "\(path) \(String(decoding: reply.body, as: UTF8.self))")
            return try JSONValue(data: reply.body)
        }
        var ids: [String] = []
        for title in ["甲", "乙"] {
            ids.append(try #require(try await write("/api/records", #"{"title":"\#(title)","artist":"示例艺人","version":"Jewel Case","obi":"无侧标","price":"100","currency":"CNY","status":"overseas","date":"2026-12-01","location":"示例店","fees":"5","releaseInfo":{"country":"CN","format":"CD","manualRelease":"1"}}"#)["ids"]?[0]?.stringValue))
        }
        _ = try await write("/api/shipments", #"{"ids":["\#(ids[0])","\#(ids[1])"],"method":"EMS","date":"2026-12-14","currency":"JPY","cost":"2000","packing":"8","packingCurrency":"CNY"}"#)
        let waiting = try await read(ledger)
        try #require(waiting.shipments[0]["ratePending"]?.boolValue == true)
        let phone = folder.appending(path: "phone")
        _ = try await LocalLedger.copy(waiting, favorites: nil, origin: "https://a.example", to: phone, load: { _, _ in nil }, progress: { _, _ in })

        ledger = try LocalLedger(directory: host, clock: TestClock(day + 2 * 86_400).clock) { _, _ in ["2026-12-14": "0.05"] }
        _ = try await ledger.respond(to: request("/api/rates/prepare", body: #"{"dates":["2026-12-14"]}"#))
        let raw = try JSONValue(data: await ledger.respond(to: request("/api/sync/changes")).body)
        try #require(raw["put"]?["shipments"]?[0]?["ratePending"] == nil)
        var settled = LedgerSnapshot()
        try settled.apply(SyncChanges(json: bumped(raw)))
        return Parcel(phone: try LocalLedger(directory: phone, clock: clock) { _, _ in throw URLError(.notConnectedToInternet) },
                      folder: folder, waiting: waiting, settled: settled)
    }

    static func read(_ ledger: LocalLedger) async throws -> LedgerSnapshot {
        var result = LedgerSnapshot()
        try result.apply(SyncChanges(data: await ledger.respond(to: request("/api/sync/changes")).body))
        return result
    }

    static func bumped(_ raw: JSONValue, note: String? = nil) -> JSONValue {
        var state = LocalRow(raw)!, put = LocalRow(state["put"])!
        put[rows: "records"] = put[rows: "records"].map { var row = $0; row.bump(); if let note { row["note"] = .string(note) }; return row }
        state["put"] = put.json
        return state.json
    }

    func offline(_ path: String, _ body: String) async throws {
        let reply = try await phone.respond(to: request(path, body: body, key: UUID().uuidString.lowercased()))
        try #require(reply.statusCode == 200, "\(String(decoding: reply.body, as: UTF8.self))")
    }

    func next(_ server: LedgerSnapshot) async throws -> LocalMergeStep? {
        try await phone.beginMerge(server: server)
        return try await phone.nextMerge(settings: server.settings, modules: server.modules ?? .null)
    }
}

private func sent(_ step: LocalMergeStep?) throws -> JSONValue {
    guard case .send(let item) = step else { throw LocalRuleError.invalid("应当发送：\(String(describing: step))") }
    return try JSONValue(data: item.body)
}

@Test func settledRateDoesNotBlockOfflineEdit() async throws {
    let parcel = try await Parcel.make()
    defer { try? FileManager.default.removeItem(at: parcel.folder) }
    let revision = parcel.record["revision"]!.intValue!
    try await parcel.offline("/api/records/metadata", #"{"id":"\#(parcel.recordID)","revision":\#(revision),"note":"手机"}"#)
    try await parcel.offline("/api/records/correction", #"{"id":"\#(parcel.recordID)","revision":\#(revision + 1),"title":"改名"}"#)
    #expect(try sent(await parcel.next(parcel.settled))["revision"]?.intValue == revision + 1)
    // 中断后再来一次，不能重复累加。
    let step = try await parcel.next(parcel.settled)
    #expect(try sent(step)["revision"]?.intValue == revision + 1)
    guard case .send(let item) = step else { return }
    try await parcel.phone.finishMerge(item, reply: nil)
    #expect(try sent(await parcel.next(parcel.settled))["revision"]?.intValue == revision + 2)
}

@Test func settledRateKeepsItsShareInPurchaseEdit() async throws {
    let parcel = try await Parcel.make()
    defer { try? FileManager.default.removeItem(at: parcel.folder) }
    let revision = parcel.record["revision"]!.intValue!, fees = parcel.settled.records[0]["fees"]!.stringValue!
    func edit(_ revision: Int, _ fees: String) -> String {
        #"{"id":"\#(parcel.recordID)","revision":\#(revision),"price":"120","currency":"CNY","date":"2026-12-01","fees":"\#(fees)","location":"示例店","buyPostage":"0.00","coupon":"0.00"}"#
    }
    try #require(fees != "5.00")
    try await parcel.offline("/api/records", edit(revision, parcel.record["fees"]!.stringValue!))
    try await parcel.offline("/api/records", edit(revision + 1, "9.00"))
    let step = try await parcel.next(parcel.settled), body = try sent(step)
    #expect(body["fees"]?.stringValue == fees && body["revision"]?.intValue == revision + 1)
    guard case .send(let item) = step else { return }
    try await parcel.phone.finishMerge(item, reply: nil)
    // 用户自己改过额外费用时，无法判断该不该加上分摊，交给用户。
    guard case .conflict = try await parcel.next(parcel.settled) else { Issue.record("应当放进待处理"); return }
}

@Test func settledParcelCanStillArrive() async throws {
    let parcel = try await Parcel.make()
    defer { try? FileManager.default.removeItem(at: parcel.folder) }
    try await parcel.offline("/api/shipment-action", #"{"id":"\#(parcel.parcelID)","action":"arrive","date":"2026-12-12"}"#)
    _ = try sent(await parcel.next(parcel.settled))
}

@Test func settledRateStillShowsRealServerEdits() async throws {
    let parcel = try await Parcel.make()
    defer { try? FileManager.default.removeItem(at: parcel.folder) }
    let revision = parcel.record["revision"]!.intValue!
    try await parcel.offline("/api/records/metadata", #"{"id":"\#(parcel.recordID)","revision":\#(revision),"note":"手机"}"#)
    var edited = parcel.settled
    let empty = JSONValue.object(LedgerTable.allCases.map { JSONMember($0.rawValue, .array([])) })
    var row = LocalRow(parcel.settled.records[0])!
    row["note"] = .string("服务器")
    row.bump()
    let put = JSONValue.object([JSONMember("records", .array([row.json])), JSONMember("sales", .array([])), JSONMember("shipments", .array([]))])
    try edited.apply(SyncChanges(json: LocalRow(dictionaryLiteral: ("cursor", .string("c")), ("epoch", .string("e")), ("version", .int(1)),
        ("reset", .bool(false)), ("put", put), ("drop", empty), ("settings", parcel.settled.settings), ("modules", parcel.settled.modules!),
        ("audit", .array([])), ("service", .object([]))).json))
    guard case .conflict = try await parcel.next(edited) else { Issue.record("应当放进待处理"); return }
}

@Test func pendingFreightKeepsPurchaseCostForDisplayOnly() async throws {
    let parcel = try await Parcel.make()
    defer { try? FileManager.default.removeItem(at: parcel.folder) }
    let waiting = Record(parcel.record)
    #expect(waiting.cost == nil)
    #expect(waiting.buyCost?.decimal == 105)
    #expect(waiting.costLabel.hasSuffix(" · 运费待折算"))
    let settled = Record(parcel.settled.records[0])
    #expect(settled.cost != nil)
    #expect(settled.buyCost == nil)
}
