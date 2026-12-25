// 灵动岛的张数、隐私与上传进度。
import Foundation
@testable import Obi
import Testing

@Test func storeTallyCountsDistinctCodesAndHidesNamesWhenLocked() throws {
    let row = try testRecord(#"{"id":"1","status":"domestic","title":"示例专辑","artist":"示例艺人","releaseInfo":{"barcode":"0123456789012"}}"#)
    let hit = try #require(StoreCheck("123456789012", records: [row.json], targets: []))
    let miss = try #require(StoreCheck("2001000000012", records: [row.json], targets: []))
    var tally = StoreTally()
    for code in ["123456789012", "0123456789012", "2001000000012"] { tally.add(code) }
    let open = tally.state(hit, hidden: false)
    #expect(open == .init(count: 2, title: "示例专辑", artist: "示例艺人", finding: .owned, copies: 1))
    let locked = tally.state(hit, hidden: true)
    #expect(locked.title == nil && locked.artist == nil && locked.finding == .owned)
    #expect(tally.state(miss, hidden: false).title == "2001000000012")
    #expect(tally.state(miss, hidden: false).finding == .missing)
    var resumed = StoreTally(before: 5)
    resumed.add("123456789012")
    #expect(resumed.state(hit, hidden: false).count == 6)
}

@Test func uploadTallyGrowsWithTheQueueAndNeverGoesBack() {
    let first = UUID(), second = UUID(), third = UUID()
    var tally = UploadTally()
    tally.update([(first, 600), (second, 400)], sending: first, fraction: 0.5)
    #expect(tally.total == 1000 && tally.sent == 300)
    #expect(tally.subtitle == "第 1 项，共 2 项")
    tally.update([(first, 600), (second, 400)], sending: first, fraction: 0)
    #expect(tally.sent == 300)
    tally.update([(second, 400), (third, 200)], sending: second, fraction: 0.5)
    #expect(tally.total == 1200 && tally.sent == 800)
    #expect(tally.subtitle == "第 2 项，共 3 项")
    tally.update([], sending: nil, fraction: 0)
    #expect(tally.sent == tally.total)
    #expect(tally.subtitle == "第 3 项，共 3 项")
}
