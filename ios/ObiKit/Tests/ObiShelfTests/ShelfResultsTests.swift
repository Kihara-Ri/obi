// 覆盖 web/src/{core/shelf-records.ts,pages/ShelfResults.tsx,pages/ShelfSummary.tsx} 的结果语义。
import Foundation
import ObiCore
import ObiShelf
import Testing

@Test func purchaseTimelineUsesReverseInsertionForSameDayAndKeepsMissingLast() throws {
    let base = try shelfSample("wywh")
    let records = [
        withFields(base, ["id": .string("first"), "date": .string("2026-10-01")]),
        withFields(base, ["id": .string("unknown"), "date": .string("")]),
        withFields(base, ["id": .string("previous"), "date": .string("2026-09-30")]),
        withFields(base, ["id": .string("last"), "date": .string("2026-10-01")]),
    ]
    let recent = ShelfResults(records, sort: .recentPurchase)
    #expect(recent.sections.map(\.title) == ["2026年10月", "2026年9月", "日期未知"])
    #expect(recent.records.compactMap(\.id) == ["last", "first", "previous", "unknown"])
    #expect(ShelfResults(records, sort: .oldestPurchase).records.compactMap(\.id)
        == ["previous", "last", "first", "unknown"])
    #expect(ShelfResults(records, sort: .recentEntry).records.compactMap(\.id)
        == ["last", "previous", "unknown", "first"])
    #expect(ShelfResults(records, sort: .recentPurchase, acquisition: false).sections.first?.id == .flat)
}

@Test func listedSortIsIndependentAndKeepsUnknownOrderLastDuringSearch() throws {
    let base = try shelfSample("wywh")
    let records = [
        withFields(base, ["id": .string("unknown"), "listingOrder": .null]),
        withFields(base, ["id": .string("old"), "listingOrder": .number("2")]),
        withFields(base, ["id": .string("new"), "listingOrder": .number("3")]),
        withFields(base, ["id": .string("off"), "listed": .bool(false)]),
    ]
    var sorts = ShelfSortPreferences()
    sorts[false] = .artist
    #expect(sorts[true] == .recentListing)
    sorts[true] = .oldestListing
    #expect(sorts[false] == .artist)
    let title = try #require(base.title)
    let listing = ShelfResults(records, query: title, filter: .listed, sort: sorts[true])
    #expect(listing.records.compactMap(\.id) == ["old", "new", "unknown"])
    #expect(ShelfResults(records, filter: .listed, sort: .recentListing).records.compactMap(\.id)
        == ["new", "old", "unknown"])
    #expect(listing.listedCount == 3 && listing.unlistedCount == 1)
    #expect(ShelfResults(records, filter: .listed, trading: false).filter == .all)
}

@Test func listingFiltersKeepPurchaseMonthsAndCountOnlyMatchingCopies() throws {
    let base = try shelfSample("wywh")
    let records = [
        withFields(base, ["id": .string("september"), "date": .string("2026-09-02"), "listed": .bool(true)]),
        withFields(base, ["id": .string("octoberListed"), "date": .string("2026-10-08"), "listed": .bool(true)]),
        withFields(base, ["id": .string("octoberUnlisted"), "date": .string("2026-10-10"), "listed": .bool(false)]),
    ]
    var sorts = ShelfSortPreferences()
    let all = ShelfResults(records, sort: sorts[false])
    #expect(ShelfResults(records, filter: .listed, sort: sorts[true]).sections.map(\.id) == [.flat])
    sorts[true] = .recentPurchase
    let listed = ShelfResults(records, filter: .listed, sort: sorts[true])
    let unlisted = ShelfResults(records, filter: .unlisted, sort: sorts[false])
    #expect(all.sections.map(\.id) == [.month("2026-10"), .month("2026-09")])
    #expect(all.sections.map(\.totals.count) == [2, 1])
    #expect(listed.sections.map(\.id) == all.sections.map(\.id))
    #expect(listed.sections.map(\.totals.count) == [1, 1])
    #expect(unlisted.sections.map(\.id) == [.month("2026-10")])
    #expect(unlisted.sections.map(\.totals.count) == [1])

    let query = try #require(base.title)
    #expect(ShelfResults(records, query: query, filter: .listed, sort: sorts[true]).sections.map(\.id) == [.flat])
    #expect(ShelfResults(records, filter: .listed, sort: sorts[true], acquisition: false).sections.map(\.id) == [.flat])
    sorts[true] = .recentListing
    #expect(ShelfResults(records, filter: .listed, sort: sorts[true]).sections.map(\.id) == [.flat])
    #expect(ShelfResults(records, filter: .unlisted, sort: sorts[false]).sections.map(\.id) == [.month("2026-10")])
}

@Test func inventorySummaryCountsKnownZeroAndIsScopedByMediumRatherThanSearch() throws {
    let base = try shelfSample("wywh")
    let records = [
        withFields(base, ["id": .string("zero"), "cost": .string("0")]),
        withFields(base, ["id": .string("decimal"), "cost": .string("2.02")]),
        withFields(base, ["id": .string("missing"), "cost": .null]),
        withFields(base, ["id": .string("vinyl"), "cost": .string("12.05"),
                          "releaseInfo": .object([.init("format", .string("12″"))])]),
    ]
    #expect(ShelfMedium.hasVinyl(in: records.map(\.json)))
    let result = ShelfResults(records, query: "kwxyz", medium: .cd)
    #expect(result.records.isEmpty && result.listedCount == 0)
    #expect(result.totals.count == 3 && result.totals.missingCostCount == 1)
    #expect(result.totals.knownCost == Decimal(string: "2.02"))
    #expect(ShelfResults([records[0]]).totals.knownCost == .zero)
    #expect(ShelfResults([records[2]]).totals.knownCost == nil)
    #expect(ShelfResults(records, acquisition: false).totals.missingCostCount == 0)
    #expect(ShelfResults(records, sort: .cost).records.compactMap(\.id) == ["vinyl", "decimal", "zero", "missing"])
}

@Test func reviewAndArtistGroupsPreserveWebSemantics() throws {
    let base = try shelfSample("wywh")
    let records = [
        withFields(base, ["id": .string("review"), "artist": .string("Pink Floyd"), "releaseInfo": .null]),
        withFields(base, ["id": .string("manual"), "artist": .string("Pink Floyd"), "date": .string("2026-10-01"),
                          "releaseInfo": .object([.init("manualRelease", .string("1"))])]),
        withFields(base, ["id": .string("gone"), "artist": .string(""), "status": .string("trash"), "releaseInfo": .null]),
    ]
    let review = ShelfResults(records, filter: .review, trading: false)
    #expect(review.reviewCount == 1)
    #expect(review.records.compactMap(\.id) == ["review"])
    let completedReview = ShelfResults([records[1]], filter: .review)
    #expect(completedReview.filter == .review)
    #expect(completedReview.records.isEmpty && completedReview.reviewCount == 0)
    let artist = ShelfResults(records, sort: .artist)
    #expect(artist.sections.first { $0.id == .artist("Pink Floyd") }?.records.compactMap(\.id) == ["manual", "review"])
    #expect(artist.sections.contains { $0.id == .artist("未知艺人") })
    let search = ShelfResults(records, query: "pink", sort: .artist)
    #expect(search.sections.first?.id == .flat)
    #expect(ShelfResults([records[2]], filter: .listed, trash: true).records.count == 1)
}

@Test func inventorySearchMatchesCopyFieldsAndKeepsExactTransportQuery() throws {
    let base = try shelfSample("wywh")
    let copy = withFields(base, ["location": .string("示例渠道"), "storage": .string("北边柜"),
                                 "note": .string("封套有标记"), "noteAlbum": .string("另册描述"), "label": .string("261209B-07")])
    #expect(ShelfSearch("示例渠道 北边柜 标记").score(copy) != nil)
    #expect(ShelfSearch("另册描述").score(copy) == nil)
    #expect(ShelfSearch("261209b07").score(copy) == 2)
    #expect(ShelfSearch("261209b08").score(copy) == nil)
    #expect(ShelfSearch("tatsuro").score(withFields(base, ["artist": .string("山下達郎")])) != nil)
    #expect(ShelfSearch("suupaa").score(withFields(base, ["title": .string("スウパー")])) != nil)
}

private func shelfSample(_ key: String) throws -> Record {
    let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let url = tests.appending(path: "ObiFlowTests/Fixtures/flow.json")
    let fixture = try JSONValue(data: Data(contentsOf: url))
    let id = try #require(fixture["ids"]?[key]?.stringValue)
    let row = try #require(fixture["initial"]?["records"]?.arrayValues?.first { $0["id"]?.stringValue == id })
    return Record(row)
}

private func withFields(_ record: Record, _ fields: [String: JSONValue]) -> Record {
    let old = record.json.objectMembers?.filter { fields[$0.key] == nil } ?? []
    return Record(.object(old + fields.map { .init($0.key, $0.value) }))
}
