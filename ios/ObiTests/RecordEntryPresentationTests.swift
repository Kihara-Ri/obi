// 核对原生新增页的金额、店铺、缺项锚点和库存回执行身份。
import Foundation
import ObiCore
import ObiEntry
import ObiSync
import Testing
@testable import Obi

@Test func entryAcceptsOnlyValidAmountTextInTheDraft() {
    #expect(EntryAmount.modelText("０１５abc", integer: true) == nil)
    #expect(EntryAmount.modelText("０１５.6", integer: true) == nil)
    #expect(EntryAmount.modelText("０１５，12", integer: false) == nil)
    #expect(EntryAmount.modelText("1.2.3", integer: false) == nil)
    #expect(EntryAmount.modelText("", integer: true) == "")
    #expect(EntryAmount.modelText("０１５０", integer: true) == "0150")
    #expect(EntryAmount.modelText(".5", integer: false) == "0.5")
    #expect(EntryAmount.modelText(".", integer: false) == "")
}

@Test func entryAmountPreviewKeepsDecimalPrecisionAndMissingAmount() {
    #expect(EntryAmount.forParsing("12.") == "12")
    #expect(EntryAmount.paid(price: "9007199254740993.01", postage: "0.10", coupon: "0.09")
            == Decimal(string: "9007199254740993.02"))
    #expect(EntryAmount.paidHint(price: "", postage: "5", coupon: "", currency: .jpy) == "实付待补（先填买入金额）")
    #expect(EntryAmount.paidHint(price: "0", postage: "", coupon: "5", currency: .jpy) == "优惠超过了买入金额加运费")
    #expect(EntryAmount.paidHint(price: "1", postage: "2", coupon: "", currency: .jpy) == "实付 3 円")
    #expect(EntryAmount.paidHint(price: "0", postage: "0", coupon: "", currency: .jpy) == nil)
}

@Test func entryShopSuggestionsMergeSpellingsAndSortByUse() {
    let names = [" 样本 店 ", "样本店", "样本店", "分店 B", " 分店 b ", "门店 C", " ", "分店 B"]
    #expect(EntryShopSuggestions.sorted(names) == ["分店 B", "样本店", "门店 C"])
    #expect(EntryShopSuggestions.sorted(names, matching: "分 店 b") == ["分店 B"])
    #expect(EntryShopSuggestions.sorted(names, matching: "新店") == [])
}

@Test func entryNeedsAlwaysMapToTheCorrespondingFormRow() {
    let expected: [EntryAnchor] = [.lookup, .medium, .title, .artist, .region, .packaging, .obi,
                                   .price, .date, .location, .status, .lookup, .cover, .photos]
    #expect(EntryNeed.allCases.map(EntryAnchor.init) == expected)
    #expect(expected.filter { !$0.acceptsInputFocus } == [.cover, .photos])
    #expect(expected.filter(\.receivesInputRequest) == [.lookup, .title, .artist, .price, .location, .lookup])
}

@Test @MainActor func entryReceiptKeepsItsSlotAndDoesNotPairByTitle() throws {
    let operation = PendingOperation(path: "/api/records", body: Data(#"{"title":"同名","artist":"原艺人"}"#.utf8), summary: "")
    let preview = try #require(LedgerModel(preview: LedgerSnapshot(), pending: [operation]).pendingNewRecords.first)
    let sameTitle = try record(id: "older")
    let created = try record(id: "new")
    let waiting = InventoryEntryItem.rows(results: [sameTitle], pending: [preview], receipts: [:], syncedIDs: [sameTitle.id])
    let receipts = [preview.id: created.id]
    let awaitingPull = InventoryEntryItem.rows(results: [sameTitle], pending: [preview, preview],
                                               receipts: receipts, syncedIDs: [sameTitle.id])
    let afterPull = InventoryEntryItem.rows(results: [sameTitle, created], pending: [preview],
                                            receipts: receipts, syncedIDs: [sameTitle.id, created.id])
    #expect(waiting == awaitingPull)
    #expect(afterPull.map(\.id) == waiting.map(\.id))
    #expect(afterPull.map(\.content) == [.record(created), .record(sameTitle)])
    let hiddenByFilter = InventoryEntryItem.rows(results: [sameTitle], pending: [preview],
                                                receipts: receipts, syncedIDs: [sameTitle.id, created.id])
    #expect(hiddenByFilter.map(\.content) == [.record(sameTitle)])
}

private func record(id: String) throws -> ShelfEntry {
    try #require(ShelfEntry(Record(.object([JSONMember("id", .string(id)), JSONMember("title", .string("同名"))]))))
}
