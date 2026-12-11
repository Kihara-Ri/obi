// 验证 web/src/core/search.ts 的交易匹配语义与 D-065 运输编号例外。
import Foundation
import ObiCore
import ObiTrade
import Testing

@Test(arguments: [
    ("want you were here", false), (" WISH  FLOYD ", true), ("Ponk Floyd", true), ("Pnik Floyd", false),
    ("pf", true), ("示例书架", true), ("示例唱片行", true), ("A-1", false),
    ("TOCP-0002", false), ("示例专辑笔记", false), ("不存在", false), ("", true),
])
func tradeSearchUsesExactlyTheWebRecordFields(query: String, matches: Bool) throws {
    let fixture = try TradeFixture()
    let id = try fixture.id("wywh")
    let record = try #require(fixture.snapshot().records.map(Record.init).first { $0.id == id })
    #expect(TradeSearch(query).matches(record) == matches)
}

@Test func tradeSearchSupportsAliasesKanaAcronymsAndExactBatchLabels() throws {
    let fixture = try TradeFixture()
    let records = try fixture.snapshot().records.map(Record.init)
    func record(_ key: String) throws -> Record {
        let id = try fixture.id(key)
        return try #require(records.first { $0.id == id })
    }
    #expect(TradeSearch("tatsuro yamashita").matches(try record("poppin")))
    #expect(TradeSearch("ty").matches(try record("poppin")))
    #expect(TradeSearch("utada hikaru").matches(try record("one-last-kiss")))
    #expect(TradeSearch("yorushika").matches(try record("natsukusa")))
    #expect(TradeSearch("渋谷").matches(try record("spiderland")))
    #expect(TradeSearch("成本未知").matches(try record("minecraft")))
    let release = #"{"title":"キュート・チャイナ","artist":"ヴァイオリン"}"#
    let kana = try Record(JSONValue(data: Data(release.utf8)))
    #expect(TradeSearch("kyuuto chaina vaiorin").matches(kana))

    let first = Record(replacing(try record("frengers").json, field: "label", with: .string("261209B-07")))
    let neighbor = Record(replacing(try record("rmp").json, field: "label", with: .string("261209B-08")))
    #expect(TradeSearch("261209b07").matches(first))
    #expect(!TradeSearch("261209B-07").matches(neighbor))
    #expect(TradeSearch("261209b").matches(first))
    #expect(TradeSearch("261209b").matches(neighbor))
}

@Test func historySearchIgnoresSaleAddressAndDoesNotCombineWordsAcrossCopies() throws {
    let snapshot = try TradeFixture().snapshot()
    #expect(TradeLedger.history(snapshot, query: "示例买家收件地").isEmpty)
    #expect(TradeLedger.history(snapshot, query: "DEMO-SINGLE").isEmpty)
    #expect(TradeLedger.history(snapshot, query: "Talking Heads").map(\.sale.orderId) == ["DEMO-1002"])
    #expect(TradeLedger.history(snapshot, query: "Talking carrie").isEmpty)
    #expect(TradeLedger.history(snapshot, query: "King Crimson 成本未知").map(\.sale.orderId) == ["DEMO-SINGLE"])
}
