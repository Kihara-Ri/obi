// 验证买入、到账、退货、旧退款和成本缺失时的网页统计口径。
import Foundation
import ObiCore
import Testing
@testable import Obi

@Test func groupsRealizedSalesAndReturnsByEventMonth() throws {
    let sales = try [
        sale(#"{"status":"complete","date":"2026-09-29","receivedDate":"2026-10-02","items":[{"net":"42.10","profit":"12.10"},{"net":"0.20","profit":null}]}"#),
        sale(#"{"status":"returned","date":"2026-09-29","receivedDate":"2026-10-02","refundDate":"2026-11-01","items":[{"net":"-4.21","profit":"-4.21","netBefore":"30.00","profitBefore":"8.00"}]}"#),
        sale(#"{"status":"refunded","date":"2026-09-29","refundDate":"2026-11-06","items":[{"net":"3.30","profit":"-0.09"}]}"#),
        sale(#"{"status":"refunded","unshipped":true,"date":"2026-12-10","items":[{"net":"99.00","profit":"99.00"}]}"#),
        sale(#"{"status":"shipping","date":"2026-12-10","items":[{"net":"99.00","profit":"99.00"}]}"#)
    ]

    let months = LedgerStatistics.months(records: [], sales: sales)
    #expect(months.map(\.id) == ["2026-10", "2026-11"])
    let october = try #require(months.first)
    let november = try #require(months.last)
    #expect(chartCents(october.net) == 7230)
    #expect(chartCents(october.profit) == 2010)
    #expect(october.sold == 3)
    #expect(october.unknownCost == 1)
    #expect(chartCents(october.knownNet) == 7210)
    #expect(chartCents(november.loss) == -421)
    #expect(chartCents(november.net) == -2670)
    #expect(chartCents(november.profit) == -1230)
    #expect(november.returned == 1)
    #expect(november.sold == 1)
}

@Test func usesLegacyDatesWhenEventDatesAreEmpty() throws {
    let sales = try [
        sale(#"{"status":"complete","date":"2026-07-10","receivedDate":"","items":[{"net":"7.00","profit":"2.00"}]}"#),
        sale(#"{"status":"returned","date":"2026-08-10","items":[{"profit":"-1.20"}]}"#),
        sale(#"{"status":"refunded","date":"2026-08-10","receivedDate":"2026-09-10","refundDate":"2026-10-10","items":[{"net":"4.10","profit":null,"netBefore":"9.10","profitBefore":null}]}"#)
    ]

    let months = LedgerStatistics.months(records: [], sales: sales)
    #expect(months.map(\.id) == ["2026-07", "2026-08", "2026-09", "2026-10"])
    #expect(months.map(\.unknownCost) == [0, 0, 1, 0])
    #expect(months.map(\.returned) == [0, 1, 0, 0])
    #expect(months.map { chartCents($0.net) } == [700, 0, 910, -500])
    #expect(months.map(\.hasNet) == [true, false, true, true])
}

@Test func onlyUsesKnownCostsAndPreservesStockBuckets() throws {
    let records = try [
        testRecord(#"{"status":"overseas","date":"2026-09-29","cost":"0.10"}"#),
        testRecord(#"{"status":"transit","date":"2026-09-30","cost":"0.20"}"#),
        testRecord(#"{"status":"domestic","date":"2026-09-30","cost":null}"#),
        testRecord(#"{"status":"sold","date":"2026-09-30","cost":"1.05"}"#),
        testRecord(#"{"status":"trash","date":"2026-10-01","cost":"99.00"}"#)
    ]
    let months = LedgerStatistics.months(records: records, sales: [])
    #expect(months.map(\.id) == ["2026-09"])
    #expect(months.first.flatMap { chartCents($0.buy) } == 135)
    #expect(months.first?.buyCount == 4)
    #expect(months.first?.buyUnknown == 1)

    let abroad = LedgerStatistics.stock(records: records.map(\.json), circulation: true)
    let collection = LedgerStatistics.stock(records: records.map(\.json), circulation: false)
    #expect(abroad.map(\.id) == ["海外库存", "海外在途", "国内库存"])
    #expect(abroad.map(\.count) == [1, 1, 1])
    #expect(collection == [StockCount(id: "收藏", count: 3)])
}

private func sale(_ source: String) throws -> Sale {
    Sale(try JSONValue(data: Data(source.utf8)))
}

@MainActor @Test func phoneLedgerUsesWebScalesAndSigns() {
    #expect(ObiType.body.rawValue == 14)
    #expect(ObiType.album.rawValue == 13.5)
    #expect(ObiType.amount.rawValue == 22)
    #expect(ObiType.tag.rawValue == 10.5)
    #expect(LedgerMoneyCharts.short(Decimal(string: "-19.50")!) == "−19")
    #expect(LedgerMoneyCharts.short(Decimal(string: "160.75")!) == "+161")
    #expect(LedgerMoneyCharts.short(12345) == "+1.2万")
    #expect(signedAmount(-19.5) == "−¥19.50")
    #expect(signedAmount(0) == "¥0.00")
}
