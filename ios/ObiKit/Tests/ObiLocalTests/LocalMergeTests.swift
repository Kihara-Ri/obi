// 重新连接时认出两边都改过的资料，也不把汇率到账和自己并入的改动当成冲突（D-074）。
import Foundation
import ObiCore
import ObiNetwork
import Testing
@testable import ObiLocal

private struct Bench {
    let host: LocalLedger, phone: LocalLedger, folder: URL

    /// 在服务器上准备好资料，再留一份到手机。
    static func make(clock: LocalClock = .init(), _ prepare: (LocalLedger) async throws -> Void) async throws -> Bench {
        let folder = temporaryFolder()
        func open(_ name: String) throws -> LocalLedger {
            try LocalLedger(directory: folder.appending(path: name), clock: clock) { _, _ in throw URLError(.notConnectedToInternet) }
        }
        let host = try open("host")
        try await prepare(host)
        _ = try await LocalLedger.copy(snapshot(host), favorites: nil, origin: "https://a.example", to: folder.appending(path: "phone"),
                                       load: { _, _ in nil }, progress: { _, _ in })
        return Bench(host: host, phone: try open("phone"), folder: folder)
    }

    func cleanUp() { try? FileManager.default.removeItem(at: folder) }

    /// 从头并到底，返回每一项的处理方式。
    func merge(limit: Int = .max) async throws -> [String] {
        var steps: [String] = []
        try await phone.beginMerge(server: snapshot(host))
        while steps.count < limit {
            let server = try await snapshot(host)
            guard let step = try await phone.nextMerge(settings: server.settings, modules: server.modules ?? .null) else { break }
            switch step {
            case .send(let item):
                let reply = try await APIClient(local: host, origin: LocalLedger.origin).post(item.path, body: item.body, idempotencyKey: item.key)
                try await phone.finishMerge(item, reply: reply.body)
                try await phone.advanceMerge(server: snapshot(host))
                steps.append("send")
            case .conflict(let item, _):
                try await phone.finishMerge(item, reply: nil)
                steps.append("conflict")
            case .skip(let item): try await phone.finishMerge(item, reply: nil); steps.append("skip")
            }
        }
        return steps
    }
}

private func snapshot(_ ledger: LocalLedger) async throws -> LedgerSnapshot {
    var result = LedgerSnapshot()
    try result.apply(SyncChanges(data: await ledger.respond(to: request("/api/sync/changes")).body))
    return result
}

@discardableResult
private func write(_ ledger: LocalLedger, _ path: String, _ body: String) async throws -> JSONValue {
    let reply = try await ledger.respond(to: request(path, body: body, key: UUID().uuidString.lowercased()))
    try #require(reply.statusCode == 200, "\(path) \(String(decoding: reply.body, as: UTF8.self))")
    return try JSONValue(data: reply.body)
}

private func add(_ ledger: LocalLedger, _ title: String, currency: String = "CNY") async throws -> String {
    try #require(try await write(ledger, "/api/records", #"{"title":"\#(title)","artist":"示例艺人","version":"Jewel Case","obi":"无侧标","price":"100","currency":"\#(currency)","date":"2026-12-01","location":"示例店","releaseInfo":{"country":"CN","format":"CD","manualRelease":"1"}}"#)["ids"]?[0]?.stringValue)
}

private func row(_ ledger: LocalLedger, _ id: String) async throws -> JSONValue {
    try #require(try await snapshot(ledger).records.first { $0["id"]?.stringValue == id })
}

@Test(arguments: ["unlist", "delete"]) func bulkActionYieldsToServerEdit(action: String) async throws {
    let bench = try await Bench.make { host in
        let id = try await add(host, "甲")
        _ = try await add(host, "乙")
        try await write(host, "/api/bulk", #"{"action":"list","ids":["\#(id)"]}"#)
    }
    defer { bench.cleanUp() }
    let rows = try await snapshot(bench.host).records, id = rows[0]["id"]!.stringValue!, other = rows[1]["id"]!.stringValue!
    try await write(bench.host, "/api/listing/details",
                    #"{"mode":"edit","entries":[{"id":"\#(id)","revision":2,"channel":"闲鱼","url":"https://example.com/new"}]}"#)
    try await write(bench.phone, "/api/bulk", #"{"action":"\#(action)","ids":["\#(id)"]}"#)
    try await write(bench.phone, "/api/bulk", #"{"action":"delete","ids":["\#(other)"]}"#)
    #expect(try await bench.merge() == ["conflict", "send"])
    let kept = try await row(bench.host, id)
    #expect(kept["listed"]?.boolValue == true && kept["listingUrl"]?.stringValue == "https://example.com/new")
}

@Test(arguments: [true, false]) func orderEditYieldsOnlyWhenDepositChanged(deposit: Bool) async throws {
    let bench = try await Bench.make { host in
        try await write(host, "/api/reservations", #"{"action":"new_order","expectedRevision":0,"customer":{"name":"示例客户"},"order":{},"items":[{"title":"甲","artist":"","deposit":"10"}]}"#)
    }
    defer { bench.cleanUp() }
    let person = try await snapshot(bench.host).settings["reservations-v1"]!["people"]![0]!
    let order = person["orders"]![0]!, item = order["items"]![0]!
    let owner = person["id"]!.stringValue!, orderID = order["id"]!.stringValue!, itemID = item["id"]!.stringValue!
    try await write(bench.host, "/api/reservations", #"{"action":"save_item","expectedRevision":1,"personId":"\#(owner)","orderId":"\#(orderID)","item":{"id":"\#(itemID)","title":"甲","artist":"","requirement":"","note":"服务器","deposit":"\#(deposit ? 50 : 10)"}}"#)
    try await write(bench.phone, "/api/reservations", #"{"action":"save_order","expectedRevision":1,"personId":"\#(owner)","order":{"id":"\#(orderID)","due":"2026-12-30","note":"","deposits":{"\#(itemID)":"10"}}}"#)
    #expect(try await bench.merge() == [deposit ? "conflict" : "send"])
    let after = try await snapshot(bench.host).settings["reservations-v1"]!["people"]![0]!["orders"]![0]!
    #expect(after["items"]![0]!["deposit"]?.stringValue == (deposit ? "50.00" : "10.00"))
    #expect(after["due"]?.stringValue == (deposit ? "" : "2026-12-30"))
}

@Test func sharedAlbumNoteYieldsToEditThroughAnotherCopy() async throws {
    let bench = try await Bench.make { host in for _ in 0..<2 { _ = try await add(host, "甲") } }
    defer { bench.cleanUp() }
    let ids = try await snapshot(bench.host).records.map { $0["id"]!.stringValue! }
    try await write(bench.host, "/api/records/metadata", #"{"id":"\#(ids[1])","revision":1,"noteAlbum":"服务器笔记"}"#)
    // 只改这张副本自己的备注，不受影响。
    try await write(bench.phone, "/api/records/metadata", #"{"id":"\#(ids[0])","revision":1,"note":"手机备注"}"#)
    try await write(bench.phone, "/api/records/metadata", #"{"id":"\#(ids[0])","revision":2,"noteAlbum":"手机笔记"}"#)
    #expect(try await bench.merge() == ["send", "conflict"])
    let kept = try await row(bench.host, ids[0])
    #expect(kept["noteAlbum"]?.stringValue == "服务器笔记" && kept["note"]?.stringValue == "手机备注")
}

@Test func ownSharedNoteEditsAreNotConflicts() async throws {
    let bench = try await Bench.make { host in for _ in 0..<2 { _ = try await add(host, "甲") } }
    defer { bench.cleanUp() }
    let ids = try await snapshot(bench.phone).records.map { $0["id"]!.stringValue! }
    for id in ids { try await write(bench.phone, "/api/records/metadata", #"{"id":"\#(id)","revision":1,"noteAlbum":"\#(id)"}"#) }
    #expect(try await bench.merge(limit: 1) == ["send"])
    #expect(try await bench.merge() == ["send"])
}

@Test func resumedMergeSeesEditsMadeWhileInterrupted() async throws {
    let bench = try await Bench.make { host in
        for title in ["甲", "乙"] {
            let id = try await add(host, title)
            try await write(host, "/api/sales", #"{"ids":["\#(id)"],"prices":{"\#(id)":"200"},"date":"2026-12-20"}"#)
        }
    }
    defer { bench.cleanUp() }
    let sales = try await snapshot(bench.host).sales.map { $0["id"]!.stringValue! }
    for sale in sales { try await write(bench.phone, "/api/sale-update", #"{"id":"\#(sale)","postage":"10"}"#) }
    #expect(try await bench.merge(limit: 1) == ["send"])
    // 断开后又离线改了两笔，期间服务器改了第二笔。第一笔上次由自己并入，不算冲突。
    try await write(bench.host, "/api/sale-update", #"{"id":"\#(sales[1])","postage":"12"}"#)
    try await write(bench.phone, "/api/sale-update", #"{"id":"\#(sales[0])","postage":"30"}"#)
    #expect(try await bench.merge() == ["conflict", "send"])
    let after = try await snapshot(bench.host).sales
    #expect(sales.map { id in after.first { $0["id"]?.stringValue == id }?["postage"]?.stringValue } == ["30.00", "12.00"])
}

@Test func unansweredWriteIsHeldWhenServerChangedMeanwhile() async throws {
    let bench = try await Bench.make { host in
        let id = try await add(host, "甲")
        try await write(host, "/api/sales", #"{"ids":["\#(id)"],"prices":{"\#(id)":"200"},"date":"2026-12-20"}"#)
    }
    defer { bench.cleanUp() }
    let server = try await snapshot(bench.host), sale = server.sales[0]["id"]!.stringValue!
    try await write(bench.phone, "/api/sale-update", #"{"id":"\#(sale)","postage":"30"}"#)
    try await bench.phone.beginMerge(server: server)
    guard case .send = try await bench.phone.nextMerge(settings: server.settings, modules: .null) else { Issue.record("应当发送"); return }
    // 请求没有送到，断网期间服务器改了同一笔。
    try await write(bench.host, "/api/sale-update", #"{"id":"\#(sale)","postage":"12"}"#)
    #expect(try await bench.merge() == ["conflict"])
    #expect(try await snapshot(bench.host).sales[0]["postage"]?.stringValue == "12.00")
}

@Test func copyKeepsFlowStepsFromServer() async throws {
    let bench = try await Bench.make { host in
        let id = try await add(host, "甲")
        try await write(host, "/api/bulk", #"{"action":"delete","ids":["\#(id)"]}"#)
        // 带到手机的操作记录只有最近一百条，之前的步骤靠副本自带的 moves 留住。
        for _ in 0..<101 { try await write(host, "/api/modules", #"{"enabled":{"acquisition":true,"trading":true,"circulation":true,"showcase":true}}"#) }
    }
    defer { bench.cleanUp() }
    let id = try #require(try await snapshot(bench.host).records.first?["id"]?.stringValue)
    let kept = try await row(bench.phone, id)["moves"]
    #expect(try await kept == row(bench.host, id)["moves"] && kept?[0]?["kind"]?.stringValue == "trash")
    try await write(bench.phone, "/api/bulk", #"{"action":"restore","ids":["\#(id)"]}"#)
    let moves = try #require(try await row(bench.phone, id)["moves"]?.arrayValues)
    #expect(moves.count == 1 && moves[0]["undone"]?.boolValue == true)
}
