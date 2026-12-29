// 用 server/routes.py 的派生样例校验 ShippingPage、SaleCard、TradesPage 与 ManagePage 的读模型。
import Foundation
import ObiCore
import ObiTrade
import Testing

@Test func shippingOrderThresholdAndSummaryReadServerAmounts() throws {
    let fixture = try TradeFixture()
    let snapshot = try fixture.snapshot("paid")
    let bundle = try fixture.sale(after: "bundle-prices")
    let delivery = try fixture.sale(after: "private-delivery")
    let cards = TradeLedger.shipping(snapshot, today: "2026-12-11")
    #expect(cards.map(\.sale.id) == [cards.first?.sale.id, bundle.id, delivery.id, try fixture.sale(after: "agent-paid").id])
    #expect(cards.first?.sale.orderId == "DEMO-1001")
    // 旧版「仅退款」保留副本 shipping，网页张数按副本状态而非可见订单明细计算。
    #expect(cards.flatMap(\.details).count == 6)
    #expect(cards.map(\.isOverdue) == [true, false, false, false])
    #expect(cards.map(\.badge)[1] == "已 7 天")
    #expect(cards[0].overdueHint == "等待较久，可以催买家确认收货")
    #expect(cards[1].channelLabel == "平台 メルカリ")
    #expect(cards[1].netLabel == "预计到手")
    #expect(cards[1].profitLabel == "预估利润")
    #expect(cards[1].countAndNote == "3 张")
    #expect(cards[1].hasUnknownProfits)
    #expect(cards[1].profit == nil)
    #expect(cards[1].knownShippingProfit == cards[1].details.compactMap { $0.item.profit?.decimal }.reduce(0, +))
    #expect(cards[2].remainingAfterDeposit == 115)
    #expect(cards[3].remainingAfterDeposit == nil)
    #expect(cards[1].charges.map(\.label) == ["成交", "扣费", "运费", "打包"])
    #expect(cards[1].charges[0].yen?.decimal == 3250)
    let summary = TradeLedger.shippingSummary(snapshot, today: "2026-12-11")
    #expect(summary.orderCount == 4)
    #expect(summary.recordCount == 7)
    #expect(summary.countLabel == "4 笔待确认收货 · 共 7 张")
    #expect(summary.overdueCount == 1)
    #expect(summary.overdueLabel == "1 笔已超过 7 天")
    #expect(summary.unknownCostLabel == "1 张成本待补")
    #expect(summary.net == decimal("422.47"))
    #expect(summary.profit == decimal("154.14"))
    #expect(summary.deposit == 20)
    #expect(TradeLedger.shipping(snapshot, today: "2026-12-12")[1].isOverdue)
    #expect(TradeLedger.shipping(snapshot, today: "2026-09-01").allSatisfy { $0.waitDays == 0 })
    let hidden = try fixture.snapshot("paid", acquisition: false)
    #expect(TradeLedger.shippingSummary(hidden, today: "2026-12-11").profit == nil)
    #expect(TradeLedger.shippingSummary(hidden, today: "2026-12-11").unknownCostLabel == nil)
    #expect(!TradeLedger.shipping(hidden, today: "2026-12-11")[1].showsProfit)
}

@Test func tradeHistoryFiltersSortAndSummaryIndependently() throws {
    let fixture = try TradeFixture()
    let snapshot = try fixture.snapshot()
    let all = TradeLedger.history(snapshot)
    #expect(all.map(\.sale.status) == ["complete", "complete", "refunded", "returned", "refunded", "returned", "complete"])
    #expect(all.map(\.badge) == ["已售出", "已售出", "未发货退款", "已退货", "已退款", "已退货", "已售出"])
    #expect(TradeFilter.allCases.map(\.title) == ["全部", "已售出", "已退款", "已退货"])
    #expect(TradeLedger.history(snapshot, filter: .complete).map(\.sale.orderId) == ["DEMO-X03", "DEMO-SINGLE", "DEMO-1002"])
    #expect(TradeLedger.history(snapshot, filter: .refunded).count == 2)
    #expect(TradeLedger.history(snapshot, filter: .returned).count == 2)
    #expect(TradeLedger.history(snapshot, filter: .returned, query: "synchronicity").count == 1)
    #expect(TradeLedger.history(snapshot, filter: .complete, query: "synchronicity").isEmpty)
    let summary = TradeLedger.completedSummary(snapshot)
    #expect(summary.orderCount == 3)
    #expect(summary.net == decimal("827.60"))
    #expect(summary.profit == decimal("326.48"))
    #expect(summary.unknownCostLabel == "2 条成本待补，未计入利润")
    let hidden = try fixture.snapshot(acquisition: false)
    #expect(TradeLedger.completedSummary(hidden).net == summary.net)
    #expect(TradeLedger.completedSummary(hidden).profit == nil)
    #expect(TradeLedger.completedSummary(hidden).unknownCostLabel == nil)
    let onlyUnknown = try TradeFixture.snapshot(records: [], sales: [fixture.sale(after: "completed-fees").json],
                                                modules: try #require(snapshot.modules))
    #expect(TradeLedger.completedSummary(onlyUnknown).profit == nil)
}

@Test func saleDetailAndCopyManagementKeepServerOrderAndIdentity() throws {
    let fixture = try TradeFixture()
    let snapshot = try fixture.snapshot()
    let sale = try fixture.sale(after: "bundle-prices")
    let detail = TradeLedger.details(of: sale, in: snapshot)
    let ids = try ["meddle", "minecraft", "dsotm-jp"].map(fixture.id)
    #expect(detail.map(\.recordID) == ids)
    #expect(detail.map { $0.record?.id } == ids)
    #expect(detail.map { $0.item.grossOriginal?.decimal } == [1100, 2050, 100])
    #expect(detail[1].record?.cost == nil)
    #expect(detail[1].item.profit == nil)
    #expect(detail[0].item.net?.decimal == decimal("12.73"))
    let copy = try fixture.id("court-jp")
    let history = try #require(TradeLedger.copyHistory(copy, in: snapshot).first)
    #expect(history.statusLabel == "已售出 · \(LedgerDate.day("2026-12-03"))到账")
    #expect(history.net?.decimal == decimal("134.38"))
    #expect(history.profit == nil)
    #expect(history.address == "示例买家收件地")
    let cancelled = try #require(TradeLedger.copyHistory(fixture.id("spiderland"), in: snapshot).first)
    #expect(cancelled.statusLabel == "已撤销")
    #expect(cancelled.profit?.decimal == decimal("-10.80"))
    #expect(try TradeLedger.copyHistory(copy, in: fixture.snapshot(trading: false)).isEmpty)
    #expect(try TradeLedger.copyHistory(fixture.id("spiderland"), in: fixture.snapshot(acquisition: false)).first?.profit == nil)
    let returned = try fixture.sale(after: "correct-return-postage")
    let card = TradeLedger.card(for: returned, in: snapshot, today: "2026-12-11")
    #expect(card.charges.map(\.label) == ["成交", "扣费", "运费", "打包", "退款", "寄回运费"])
    #expect(card.charges.last?.cny == decimal("4.12"))
    #expect(card.actions == [.undoRefund, .returnPostage])
    #expect(card.returnPostageTitle == "修改寄回运费")
    #expect(TradeLedger.card(for: try fixture.sale(after: "clear-return-postage"), in: snapshot,
                            today: "2026-12-11").returnPostageTitle == "填寄回运费")
}

@Test func externalAgentOrderAndTwoSettlementFactsUseActualReceiptDate() throws {
    let fixture = try TradeFixture()
    let paid = try #require(TradeLedger.shipping(fixture.snapshot("paid"), today: "2026-12-11").last)
    #expect(paid.agent?.hasPaidOrder == true)
    #expect(paid.agent?.orderID == "DEMO-X03")
    #expect(paid.agent?.itemID == "98765432")
    #expect(paid.agent?.paidDate == "2026-12-10")
    #expect(paid.agent?.isAgentSettled == false)
    #expect(paid.agent?.buyerReceived == nil)
    let partial = try #require(TradeLedger.shipping(fixture.snapshot("partial"), today: "2026-12-11").last)
    #expect(partial.agent?.settledDate == "2026-12-11")
    #expect(partial.agent?.buyerReceived == false)
    #expect(partial.agent?.isAgentSettled == false)
    let final = try fixture.snapshot()
    #expect(TradeLedger.shipping(final, today: "2026-12-11").allSatisfy { $0.sale.id != paid.sale.id })
    let first = try #require(TradeLedger.history(final).first)
    #expect(first.sale.id == paid.sale.id)
    #expect(first.agent?.settledDate == first.sale.receivedDate)
    #expect(first.agent?.buyerReceived == true)
    #expect(first.agent?.isAgentSettled == true)
    #expect(first.info == ["\(LedgerDate.day("2026-12-10"))售出", "\(LedgerDate.day("2026-12-11"))到账", "单 DEMO-X03"])
    #expect(first.details.first?.record?.status == .sold)
    #expect(first.actions == [.editCosts])
    #expect(TradeLedger.history(final).dropFirst().allSatisfy { $0.agent == nil })
}

@Test func shippingUsesCreationTimeToBreakSaleDateTies() throws {
    let fixture = try TradeFixture()
    let snapshot = try fixture.snapshot()
    let early = try fixture.sale(after: "private-delivery")
    let late = try fixture.sale(after: "bundle-prices")
    let sales = [
        replacing(late.json, field: "createdAt", with: .string("2026-12-11T12:00:01")),
        replacing(early.json, field: "createdAt", with: .string("2026-12-11T12:00:00")),
    ]
    let ordered = try TradeFixture.snapshot(records: snapshot.records, sales: sales,
                                            modules: try #require(snapshot.modules))
    #expect(TradeLedger.shipping(ordered, today: "2026-12-11").map(\.sale.id) == [early.id, late.id])
}

@Test func recordSaleSelectionUsesRealInventoryAndKeepsSelectionOrder() throws {
    let fixture = try TradeFixture()
    let snapshot = try fixture.snapshot("paid")
    let domestic = try [fixture.id("ants"), fixture.id("american-football")]
    let overseas = try fixture.id("dsotm-en")
    let transit = try fixture.id("mbdtf")
    #expect(TradeLedger.saleRecords(domestic, in: snapshot, fromBulkBar: true)?.compactMap(\.id) == domestic)
    #expect(TradeLedger.saleRecords([domestic[0]], in: snapshot, fromBulkBar: true)?.count == 1)
    #expect(TradeLedger.saleRecords([overseas], in: snapshot, fromBulkBar: false)?.first?.status == .overseas)
    #expect(TradeLedger.saleRecords([overseas], in: snapshot, fromBulkBar: true) == nil)
    #expect(TradeLedger.saleRecords([transit], in: snapshot, fromBulkBar: false) == nil)
    #expect(TradeLedger.saleRecords([domestic[0], domestic[0]], in: snapshot, fromBulkBar: true) == nil)
    #expect(TradeLedger.saleRecords([domestic[0], ""], in: snapshot, fromBulkBar: true) == nil)
    let closed = try fixture.snapshot("paid", trading: false)
    #expect(TradeLedger.saleRecords(domestic, in: closed, fromBulkBar: true) == nil)
    let combined = try TradeFixture.snapshot(records: snapshot.records, sales: snapshot.sales,
        modules: .object([JSONMember("enabled", .object([JSONMember("circulation", .bool(false))]))]))
    #expect(TradeLedger.saleRecords([domestic[0], overseas], in: combined, fromBulkBar: true)?.count == 2)
    #expect(TradeLedger.copyHistory(try fixture.id("court-jp"), in: combined).count == 1)
}

@Test func shippingSummaryExcludesPendingOrderAmountsButKeepsServerTaskCount() throws {
    let fixture = try TradeFixture()
    let snapshot = try fixture.snapshot("paid")
    let cards = TradeLedger.shipping(snapshot, today: "2026-12-11")
    let allIDs = Set(cards.compactMap { $0.sale.id.map { Array($0.utf8) } })
    let bundleID = try #require(fixture.sale(after: "bundle-prices").id)
    let all = TradeLedger.shippingSummary(snapshot, today: "2026-12-11")
    let withoutBundle = TradeLedger.shippingSummary(snapshot, today: "2026-12-11",
                                                    excludingAmountsFor: [Array(bundleID.utf8)])
    #expect(withoutBundle.orderCount == all.orderCount)
    #expect(withoutBundle.unknownCostCount == 0)
    #expect(withoutBundle.net == (all.net ?? 0) - (cards[1].net ?? 0))
    let hidden = TradeLedger.shippingSummary(snapshot, today: "2026-12-11", excludingAmountsFor: allIDs)
    #expect(hidden.orderCount == all.orderCount)
    #expect(hidden.net == nil)
    #expect(hidden.profit == nil)
    #expect(hidden.deposit == nil)
}
