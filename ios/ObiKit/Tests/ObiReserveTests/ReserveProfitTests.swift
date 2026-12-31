import Foundation
import ObiCore
import ObiReserve
import Testing

/// 价格留空按全款；填了价格的收尾款；成本缺失不算毛利。与 web/src/core/reserve-profit.ts 同口径。
@Test func reservePriceAndProfit() throws {
    let personJSON = try JSONValue(data: Data("""
    {"id":"p","name":"客户","orders":[{"id":"o","deposit":"0.00","items":[
     {"id":"a","status":"found","recordId":"r1","deposit":"20.00","price":"120.00","postage":"12.00"},
     {"id":"b","status":"wanted","deposit":"30.00"},
     {"id":"c","status":"wanted"}]}]}
    """.utf8))
    let person = try #require(ReservePerson(personJSON))
    let recordJSON = try JSONValue(data: Data(#"{"id":"r1","title":"A","status":"domestic","cost":"62.00"}"#.utf8))
    let record = Record(recordJSON)
    let totals = ReserveTotals([person]) { $0 == "r1" ? record : nil }
    #expect(totals.receivable == 150)
    #expect(totals.deposit == 50)
    #expect(totals.balance == 100)
    #expect(totals.profit == 46)
    #expect(totals.counted == 1 && totals.unpriced == 1 && totals.unknownCost == 1)
    #expect(totals.profitLine == "¥46　38%")
    let delivery = try #require(ReserveDelivery(person, records: [record]))
    #expect(delivery.prices == ["r1": "120.00"])
    #expect(delivery.due == ["r1": "100"])
}
