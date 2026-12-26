// 顶部通知的文字拆分与导出面板的算价示例，例子与 web/tests/notice.test.mjs 相同。
import Foundation
@testable import Obi
import Testing

@Test func noticeSplitsActionAndObjectLikeWeb() {
    #expect(NoticeText.split("新增 · Atom Heart Mother") == ("新增", "Atom Heart Mother"))
    #expect(NoticeText.split("已调回海外") == ("已调回海外", ""))
    #expect(NoticeText.split("副本资料已变化，请重新打开清单核对。") == ("", "副本资料已变化，请重新打开清单核对。"))
    #expect(NoticeText.split("Upload complete") == ("", "Upload complete"))
    #expect(NoticeText.split("这是一个很长很长的动作 · X") == ("", "这是一个很长很长的动作 · X"))
    #expect(abs(NoticeText.width("ab新") - 2.1) < 0.0001)
}

@Test func priceExamplePicksMedianKnownCost() throws {
    let rows = try [#"{"id":"b","title":"B","cost":"183.2"}"#, #"{"id":"a","title":"A","cost":"100"}"#,
                    #"{"id":"c","title":"C","cost":null}"#].map(testRecord)
    let example = try #require(PriceExample(rows, rate: 15, fee: 10, profit: 50))
    #expect(example.title == "A" && example.own == 100 && example.labor == 25 && example.shown == 125)
    #expect(example.profit == 50 && example.price == 175)
    let more = try #require(PriceExample(rows + [testRecord(#"{"id":"d","title":"D","cost":"300"}"#)], rate: 15, fee: 10, profit: 50))
    #expect(more.title == "B" && more.shown == 221 && more.price == 271)
    #expect(PriceExample([try testRecord(#"{"id":"c","title":"C","cost":""}"#)], rate: 15, fee: 10, profit: 50) == nil)
}
