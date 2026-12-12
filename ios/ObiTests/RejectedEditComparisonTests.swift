// 对照买入金额时忽略小数位格式，保留缺失值与币种的实际差异。
import Foundation
@testable import Obi
import ObiCore
import ObiSync
import Testing

@MainActor
@Test func rejectedPurchaseComparesDecimalAmountsWithTheirCurrencies() throws {
    let body = Data(#"{"price":"2200","currency":"JPY","fees":"0","coupon":"0","buyPostage":"0"}"#.utf8)
    let edit = PendingOperation(path: "/api/records", body: body, summary: "编辑买入信息")
    let row = try JSONValue(data: Data(#"{"price":"2350.00","currency":"JPY","fees":"0.00","coupon":null,"buyPostage":"0.00"}"#.utf8))
    let differences = RejectedEditComparison(operation: edit, record: Record(row)).differences
    #expect(Set(differences.map(\.id)) == ["price", "coupon"])
    let price = try #require(differences.first { $0.id == "price" })
    #expect(price.original == "2200 円")
    #expect(price.current == "2350.00 円")
    let changed = try JSONValue(data: Data(#"{"price":"2200.00","currency":"CNY","fees":"0.00"}"#.utf8))
    let fields = RejectedEditComparison(operation: edit, record: Record(changed)).differences
    #expect(fields.contains { $0.id == "price" && $0.current == "2200.00 元" })
    #expect(!fields.contains { $0.id == "fees" })
}
