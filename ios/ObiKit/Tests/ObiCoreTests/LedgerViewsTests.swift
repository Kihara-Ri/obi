// 验证类型化视图可容忍缺失与错型，并保留未识别的原始字段。
import Foundation
import ObiCore
import Testing

private func json(_ wire: String) throws -> JSONValue {
    try JSONValue(data: Data(wire.utf8))
}

@Test func recordAndReleaseRemainReadOnlyViews() throws {
    let row = try json("""
    {"id":"r1","title":"唱片","artist":false,"status":"future","currency":"JPY","price":"1145.00",
     "actual":"","cost":null,"listed":true,"photoCount":2,"revision":4,
     "releaseInfo":{"catalogNumber":"ABC-01","barcode":"12345","country":"JP","discCount":"2",
                    "tracklist":["曲目"],"barcodes":[123],"futureField":{"z":1,"a":2}},
     "futureField":[true,null]}
    """)
    let record = Record(row)
    let release = try #require(record.releaseInfo)
    #expect(record.id == "r1")
    #expect(record.title == "唱片")
    #expect(record.artist == nil)
    #expect(record.status == .other("future"))
    #expect(record.currency == .jpy)
    #expect(record.price?.original == "1145.00")
    #expect(record.actual == nil)
    #expect(record.cost == nil)
    #expect(record.listed == true)
    #expect(record.photoCount == 2)
    #expect(record.revision == 4)
    #expect(release.catalogNumber == "ABC-01")
    #expect(release.barcode == "12345")
    #expect(release.discCount == "2")
    #expect(release.tracklist == ["曲目"])
    #expect(release.barcodes == nil)
    #expect(release.json["futureField"]?.objectMembers?.map(\.key) == ["z", "a"])
    #expect(record.json == row)
    #expect(Record(try json(#"{"status":5,"releaseInfo":["wrong"]}"#)).releaseInfo == nil)
    #expect(Record(.null).title == nil)
}

@Test func saleAndShipmentExposeOriginalAndDerivedAmounts() throws {
    let saleRow = try json("""
    {"id":"s1","status":"shipping","gross":"50.00","currency":"JPY","grossOriginal":"1000.00",
     "items":[{"recordId":"r1","packing":"2.00","net":"45.00","profit":null,"future":"留存"}]}
    """)
    let sale = Sale(saleRow)
    let item = try #require(sale.items?.first)
    #expect(sale.id == "s1")
    #expect(sale.status == "shipping")
    #expect(sale.gross?.original == "50.00")
    #expect(sale.grossOriginal?.original == "1000.00")
    #expect(item.recordId == "r1")
    #expect(item.packing?.original == "2.00")
    #expect(item.net?.original == "45.00")
    #expect(item.profit == nil)
    #expect(item.json["future"] == .string("留存"))
    #expect(sale.json == saleRow)
    #expect(Sale(try json(#"{"items":[false]}"#)).items == nil)
    #expect(Sale(try json(#"{"items":[]}"#)).items == [])

    let shipmentRow = try json("""
    {"id":"p1","method":"EMS","status":"transit","batch":"261209","cost":"21.00","costOriginal":"420.00",
     "items":[{"recordId":"r1","fee":"21.00","feeOriginal":"420.00","packingOriginal":false}]}
    """)
    let shipment = Shipment(shipmentRow)
    let shipmentItem = try #require(shipment.items?.first)
    #expect(shipment.batch == "261209")
    #expect(shipment.cost?.original == "21.00")
    #expect(shipment.costOriginal?.original == "420.00")
    #expect(shipmentItem.recordId == "r1")
    #expect(shipmentItem.fee?.original == "21.00")
    #expect(shipmentItem.feeOriginal?.original == "420.00")
    #expect(shipmentItem.packingOriginal == nil)
    #expect(shipmentItem.json == shipmentRow["items"]?[0])
    #expect(shipment.json == shipmentRow)
}

@Test func auditAndModuleViewsRespectWireTypes() throws {
    let audit = AuditEntry(try json(#"{"id":7,"at":"2026-12-11","action":"edit","data":"{\"x\":1}"}"#))
    #expect(audit.id == 7)
    #expect(audit.at == "2026-12-11")
    #expect(audit.action == "edit")
    #expect(audit.data == #"{"x":1}"#)
    #expect(AuditEntry(try json(#"{"id":"7","data":{"x":1}}"#)).id == nil)
    #expect(AuditEntry(.null).data == nil)

    let moduleRow = try json("""
    {"enabled":{"trading":false,"acquisition":true,"circulation":true,"showcase":"true","future":true},
     "configured":true,"needsSetup":false,"startPage":"domestic"}
    """)
    let modules = Modules(moduleRow)
    #expect(modules.trading == false)
    #expect(modules.acquisition == true)
    #expect(modules.circulation == true)
    #expect(modules.showcase == nil)
    #expect(modules.configured == true)
    #expect(modules.needsSetup == false)
    #expect(modules.startPage == "domestic")
    #expect(modules.json == moduleRow)
}
