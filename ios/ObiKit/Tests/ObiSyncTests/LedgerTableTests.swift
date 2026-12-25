// 验证细粒度订阅、首行匹配、Unicode 标识及退出时的缓存失效。
import Foundation
import Observation
import ObiCore
import Synchronization
import Testing
@testable import ObiSync

private func sample(_ ids: [String], sales: String = "[]", settings: String = "{}") throws -> LedgerSnapshot {
    let records = ids.map { ["id": $0] }
    let rows = String(decoding: try JSONEncoder().encode(records), as: UTF8.self)
    let json = """
        {"cursor":"test","epoch":"test","version":1,"reset":true,
         "put":{"records":\(rows),"sales":\(sales),"shipments":[]},
         "drop":{"records":[],"sales":[],"shipments":[]},"modules":{},"settings":\(settings),"audit":[],"service":{}}
        """
    var result = LedgerSnapshot()
    try result.apply(SyncChanges(data: Data(json.utf8)))
    return result
}

@MainActor @Test func subscriptionsOnlyChangeWithTheirTable() throws {
    let model = LedgerModel(preview: try sample(["one"]))
    let changed = Mutex<[String]>([])
    withObservationTracking {
        _ = model.tables.copies
        _ = model.tables.record(bytes: Array("one".utf8))
    } onChange: { changed.withLock { $0.append("records") } }
    withObservationTracking {
        _ = model.tables.sales
    } onChange: { changed.withLock { $0.append("sales") } }
    model.snapshot = try sample(["one"], settings: #"{"revision":1}"#)
    #expect(changed.withLock { $0 }.isEmpty)
    model.snapshot = try sample(["one"], sales: #"[{"id":"sale"}]"#)
    #expect(changed.withLock { $0 } == ["sales"])
    model.snapshot = try sample(["two"])
    #expect(changed.withLock { $0 } == ["sales", "records"])
    #expect(model.tables.copies.map(\.json) == model.snapshot.records)
    #expect(model.tables.record(bytes: Array("one".utf8)) == nil)
}

@MainActor @Test func lookupPreservesBothIdentifierSemantics() throws {
    let a = "é", b = "e\u{301}"
    let model = LedgerModel(preview: try sample([a, b]))
    let tables = model.tables
    #expect(tables.record(bytes: Array(b.utf8)) == model.snapshot.records[1])
    #expect(tables.firstCopy(matching: b)?.json == model.snapshot.records[0])
    model.snapshot = try sample([b, a])
    #expect(tables.record(bytes: Array(b.utf8)) == model.snapshot.records[0])
    #expect(tables.firstCopy(matching: a)?.json == model.snapshot.records[0])
    model.finishSignOut()
    #expect(tables.firstCopy(matching: a) == nil)
    #expect(tables.record(bytes: Array(b.utf8)) == nil)
    #expect(tables.copies.isEmpty)
}
