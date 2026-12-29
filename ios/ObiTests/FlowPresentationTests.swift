// 核对原生确认语、待处理匹配及标签提示，对照 web/src/forms/ConfirmForm.tsx、LabelSheetForm.tsx。
@testable import Obi
import Foundation
import ObiCore
import ObiFlow
import ObiSync
import Testing

@Test func shipmentConfirmationUsesWebCopyAndLocalCalendarDay() throws {
    #expect(ShipmentConfirmation.arrive.message(count: 3) == "整包 3 张专辑转入国内库存。")
    #expect(ShipmentConfirmation.undoArrival.message(count: 3) == "这批专辑将退回「海外在途」，签收日期清空。")
    #expect(ShipmentConfirmation.cancel.message(count: 3) == "包裹取消，专辑退回「海外库存」，运费分摊从成本中扣回。")
    let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
    let losAngeles = try #require(TimeZone(identifier: "America/Los_Angeles"))
    for zone in [tokyo, losAngeles] {
        let day = try #require(FlowDay.pickerDate("2026-08-19", timeZone: zone))
        let request = try ShipmentConfirmation.arrive.request(shipmentID: "parcel", date: FlowDay.today(now: day, timeZone: zone))
        let json = try JSONValue(data: request.body)
        #expect(json["date"]?.stringValue == "2026-08-19")
        #expect(json["action"]?.stringValue == "arrive")
    }
    #expect(FlowDay.pickerDate("2026-02-29") == nil)
}

@Test func shipmentRejectionAndRecordQueueAreScopedByPathActionAndIdentity() throws {
    let undoArrival = try FlowPayload.undoArrival(id: "parcel")
    let remove = try FlowPayload.moveToTrash(ids: ["r1", "r2"])
    let otherParcel = try FlowPayload.undoArrival(id: "other")
    let operation = PendingOperation(path: undoArrival.path, body: undoArrival.body, summary: undoArrival.summary,
                                     state: .needsAttention(status: 400, message: "副本不在国内库存"))
    let delete = PendingOperation(path: remove.path, body: remove.body, summary: remove.summary)
    let other = PendingOperation(path: otherParcel.path, body: otherParcel.body, summary: otherParcel.summary)
    let items = [operation, delete, other]
    let scoped = FlowQueuePresentation.operations(items, paths: ["/api/shipment-action"], id: "parcel", action: "undo_arrive")
    #expect(scoped == [operation])
    #expect(FlowQueuePresentation(scoped) == .rejected)
    #expect(FlowQueuePresentation.rejection(scoped) == "副本不在国内库存")
    let second = FlowQueuePresentation.operations(items, paths: ["/api/bulk"], id: "r2", action: "delete")
    #expect(second == [delete])
    #expect(FlowQueuePresentation(second) == .waiting)
    #expect(FlowQueuePresentation([]) == .empty)
}

@Test func inventoryBulkPlanKeepsWebOrderingAndDedicatedSaleSlot() {
    let records: [Record] = []
    let domestic = InventoryBulkAction.available(selection: InventorySelection(), results: records,
                                               shelf: .domestic, snapshot: LedgerSnapshot())
    let overseas = InventoryBulkAction.available(selection: InventorySelection(), results: records,
                                               shelf: .overseas, snapshot: LedgerSnapshot())
    let first = InventoryActionPlan(domestic)
    #expect(first.inline.map(\.kind) == [.sell, .list])
    #expect(first.more.map(\.kind) == [.toOverseas, .moveToTrash])
    let second = InventoryActionPlan(overseas)
    #expect(second.inline.map(\.kind) == [.ship, .list, .moveToTrash])
    #expect(second.more.isEmpty)
    #expect(second.inline.allSatisfy { $0.disabledReason == "请先选择专辑" })
}

@Test func labelAndRefundCopyKeepPageCountAndModuleLanguage() {
    #expect(!LabelSheet.instructions(count: 24).contains("页"))
    #expect(LabelSheet.instructions(count: 25).contains("25 张，2 页"))
    #expect(RefundCopy.hint(mode: nil, circulation: true).hasPrefix("先选场景"))
    #expect(RefundCopy.hint(mode: .returned, circulation: false).contains("我的收藏"))
}

@Test func saleEntryRequiresInventoryAndTrading() throws {
    for status in ["domestic", "overseas", "transit", "shipping", "sold", "trash"] {
        let record = try testRecord(#"{"id":"copy","status":"\#(status)"}"#)
        #expect(StockSale.eligible(record, trading: true) == ["domestic", "overseas"].contains(status))
        #expect(!StockSale.eligible(record, trading: false))
    }
}

@Test func bulkDockOnlySellsVisibleSelection() throws {
    let first = try testRecord(#"{"id":"one","status":"domestic"}"#)
    let second = try testRecord(#"{"id":"two","status":"domestic","listed":true}"#)
    var selection = InventorySelection()
    selection.begin()
    selection.toggle(second)
    selection.toggle(first)
    func plan(_ rows: [Record]) -> InventoryActionPlan {
        InventoryActionPlan(InventoryBulkAction.available(selection: selection, results: rows,
                                                          shelf: .domestic, snapshot: LedgerSnapshot()))
    }
    func sold(_ rows: [Record]) -> [String]? { plan(rows).inline.first { $0.kind == .sell }?.ids }
    #expect(sold([first, second]) == ["two", "one"])
    #expect(sold([first]) == ["one"])
    #expect(plan([second]).inline.map(\.kind) == [.sell, .unlist])
    #expect(sold([]) == [])
}

@Test func stockSwipeUsesHalfWidthThresholdAndElasticEdges() {
    for width: CGFloat in [76, 152] {
        let distance = StockSwipeDistance(width: width)
        #expect(!distance.settlesOpen(open: false, translation: -width / 2))
        #expect(distance.settlesOpen(open: false, translation: -width / 2 - 1))
        #expect(!distance.settlesOpen(open: true, translation: width / 2 + 1))
        #expect(distance.settlesOpen(open: true, translation: width / 2 - 1))
        #expect(distance.offset(open: true, translation: -30) == -width - 10)
        #expect(distance.offset(open: false, translation: 30) == 10)
    }
}
