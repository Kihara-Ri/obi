import ObiCore
@testable import ObiEntry
import Testing

@Test func batchPurchaseDistributesMinorUnitsExactly() throws {
    #expect(try BatchPurchase.allocate("1001", count: 3, currency: .jpy) == [334,334,333])
    #expect(try BatchPurchase.allocate("0.02", count: 3, currency: .cny) == [1,1,0])
    #expect(throws: BatchPurchase.Invalid.self) { try BatchPurchase.allocate("1.5", count: 2, currency: .jpy) }
    var batch = BatchPurchase()
    batch.date = "2026-01-01"; batch.location = "Example"; batch.order = "EXAMPLE"
    batch.coupon = "1000"; batch.postage = "101"; batch.fees = "0.03"
    let rows = [1300,2000,1800,2800,2800].enumerated().map { i,p in
        textFields(["title":"T","price":String(p),"currency":"JPY","purchaseDraft":"d"+String(i)])
    }
    let items = try batch.items(rows)
    #expect(items.map { $0.text("coupon") } == Array(repeating: "200", count: 5))
    #expect(items.map { $0.text("buyPostage") } == ["21","20","20","20","20"])
    #expect(items.map { $0.text("fees") } == ["0.01","0.01","0.01","0.00","0.00"])
    #expect(items[4].text("purchaseDraft") == "d4")
    #expect(throws: BatchPurchase.Invalid.self) { try batch.items([rows[0],rows[0]]) }
}
@Test func quantityUsesOneStockLotAndConsumesDistinctDrafts() throws {
    var batch=BatchPurchase()
    batch.date="2026-01-01"; batch.location="Example"; batch.coupon="101"
    let row=try rawJSON(#"{"title":"T","price":"800","currency":"JPY","purchaseDraft":"one","_quantity":2,"_lot":"00000000-0000-4000-8000-000000000001","_siblings":[{"id":"two","note":"copy two"}],"photos":["photo1"]}"#)
    let items=try batch.items([row])
    #expect(items.count==2)
    #expect(items[0]["stockLot"]==items[1]["stockLot"])
    #expect(items.map{$0.text("purchaseDraft")} == ["one","two"])
    #expect(items.map{$0.text("coupon")} == ["51","50"])
    #expect(items[1]["photos"] == .array([]))
}
