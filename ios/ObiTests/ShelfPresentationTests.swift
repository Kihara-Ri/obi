// 核对库存分段、摘要、空态和上架队列，对照 web/src/pages/{ShelfPage,ShelfSummary,ShelfListedSeg}.tsx。
import Foundation
import ObiFlow
import ObiShelf
import ObiSync
import Testing
@testable import Obi

@Test func shelfPresentationShowsCountsAndDisablesEmptyUnselectedSegments() throws {
    let copy = try testRecord(#"{"id":"a","status":"domestic","listed":true}"#)
    let all = ShelfResults([copy])
    #expect(ShelfPresentation.listingCount(.all, results: all) == nil)
    #expect(ShelfPresentation.listingCount(.listed, results: all) == 1)
    #expect(ShelfPresentation.listingLabel(.all, results: all) == "全部")
    #expect(ShelfPresentation.listingLabel(.listed, results: all) == "已上架 1")
    #expect(ShelfPresentation.listingLabel(.unlisted, results: all, spoken: true) == "未上架 0 张，不可选")
    #expect(ShelfPresentation.listingSelection(.review) == .all)
    #expect(!ShelfPresentation.canChoose(.unlisted, results: all))
    let selected = ShelfResults([copy], filter: .unlisted)
    #expect(ShelfPresentation.canChoose(.unlisted, results: selected))
    #expect(ShelfPresentation.listingLabel(.unlisted, results: selected, spoken: true) == "未上架 0 张")
    #expect(ShelfPresentation.location("国内", count: 1) == "国内 1")
    #expect(ShelfPresentation.reviewAction(active: false) == "只看这些")
    #expect(ShelfPresentation.reviewAction(active: true) == "显示全部")
    #expect(ShelfPresentation.costMissing(2) == "另有 2 张成本待补，未计入")
    #expect(ShelfDisplay.list.other.label == "卡片视图")
    #expect(ShelfDisplay.cards.other.label == "列表视图")
}

@Test func listingPresentationScopesPendingActionsToCopyAndOperation() {
    func operation(_ path: String, _ body: String, state: PendingState = .waiting) -> PendingOperation {
        PendingOperation(path: path, body: Data(body.utf8), summary: "操作", state: state)
    }
    let edit = operation("/api/listing/details", #"{"mode":"edit","entries":[{"id":"a"}]}"#)
    let unlist = operation("/api/bulk", #"{"action":"unlist","ids":["b"]}"#,
                           state: .needsAttention(status: 409, message: "资料已变更"))
    let trash = operation("/api/bulk", #"{"action":"delete","ids":["a"]}"#)
    let operations = [edit, unlist, trash]
    #expect(ListingPresentation.operations(operations, id: "a") == [edit])
    #expect(ListingPresentation.operations(operations, id: "b") == [unlist])
    #expect(ListingPresentation.blocksAction([edit], busy: false))
    #expect(!ListingPresentation.blocksAction([unlist], busy: false))
    #expect(ListingPresentation.blocksAction([], busy: true))
    #expect(ListingPresentation.title(count: 1, editing: false) == "标记上架")
    #expect(ListingPresentation.title(count: 2, editing: false) == "批量上架")
    #expect(ListingPresentation.title(count: 1, editing: true) == "编辑上架信息")
    #expect(ListingPresentation.label(.list) == "上架")
    #expect(ListingPresentation.label(.unlist) == "取消上架")
}

@Test func shelfSummaryAndToolbarReflectActiveScope() {
    #expect(ShelfPresentation.costTitle(circulation: true, count: 3) == "总成本")
    #expect(ShelfPresentation.costTitle(circulation: false, count: 3) == "总成本 · 3 张")
    #expect(!ShelfPresentation.hasActiveFilters(medium: .all, filter: .all))
    #expect(!ShelfPresentation.hasActiveFilters(medium: .all, filter: .listed))
    #expect(ShelfPresentation.hasActiveFilters(medium: .cd, filter: .all))
    #expect(ShelfPresentation.hasActiveFilters(medium: .all, filter: .review))
}

@Test func shelfEmptyPresentationDistinguishesInventoryFromFilters() throws {
    let listed = try testRecord(#"{"id":"listed","status":"domestic","title":"Wish You Were Here","listed":true,"releaseInfo":{"manualRelease":"1"}}"#)
    let unlisted = try testRecord(#"{"id":"unlisted","status":"domestic","title":"Meddle"}"#)
    func empty(_ results: ShelfResults, emptyScope: Bool = false, query: String = "",
               medium: ShelfMedium = .all) -> ShelfEmptyPresentation {
        ShelfPresentation.inventoryEmpty(scopeIsEmpty: emptyScope, overseas: false, circulation: true,
                                         medium: medium, searching: !query.isEmpty, results: results)
    }
    #expect(empty(ShelfResults([], query: "Meddle"), emptyScope: true, query: "Meddle")
        == ShelfEmptyPresentation(title: "库存是空的", resetTitle: nil))
    #expect(empty(ShelfResults([unlisted], filter: .listed))
        == ShelfEmptyPresentation(title: "没有已上架的专辑", resetTitle: "显示全部"))
    #expect(empty(ShelfResults([listed], filter: .unlisted))
        == ShelfEmptyPresentation(title: "没有未上架的专辑", resetTitle: "显示全部"))
    #expect(empty(ShelfResults([listed], filter: .review))
        == ShelfEmptyPresentation(title: "没有未核对版本", resetTitle: "显示全部"))
    #expect(empty(ShelfResults([unlisted], query: "Meddle", filter: .listed), query: "Meddle").title
        == "没有已上架的专辑")
    #expect(empty(ShelfResults([unlisted], query: "no match", filter: .listed), query: "no match")
        == ShelfEmptyPresentation(title: "没有找到匹配的专辑", resetTitle: "显示全部"))
    #expect(empty(ShelfResults([unlisted], medium: .vinyl), medium: .vinyl)
        == ShelfEmptyPresentation(title: "这里没有黑胶", resetTitle: "显示全部"))
}
