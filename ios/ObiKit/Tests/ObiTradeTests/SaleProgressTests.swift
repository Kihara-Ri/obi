// 定金、尾款日、发货状态和合并寄出：请求逐字节比对网页，读模型用服务端派生的样例。
import Foundation
import ObiCore
import ObiTrade
import Testing

private func expectBytes(_ request: TradeRequest, _ fixture: TradeFixture, _ name: String) throws {
    let entry = try #require(fixture.cases.first { $0["name"]?.stringValue == name })
    #expect(entry["request"]?.stringValue == String(decoding: request.body, as: UTF8.self), Comment(rawValue: name))
    #expect(entry["path"]?.stringValue == request.path)
}

private func copyNamed(_ key: String, _ fixture: TradeFixture, _ snapshot: LedgerSnapshot) throws -> Record? {
    let id = try fixture.id(key)
    return snapshot.records.map(Record.init).first { $0.id == id }
}

@Test func progressReadsStageBadgeAndSummary() throws {
    let fixture = try TradeFixture()
    let waiting = try fixture.snapshot("waiting")
    let cards = TradeLedger.shipping(waiting, today: "2027-02-09")
    let held = try #require(cards.first { $0.sale.stage == .balance })
    let mate = try #require(cards.first { $0.sale.stage == .ship })
    #expect(held.badge == "等尾款 · 2月10日")
    #expect(held.sale.owed == 110)
    #expect(held.remainingAfterDeposit == 110)
    #expect(!held.isOverdue && held.overdueHint == nil)
    #expect(held.actions == [.editCosts, .payBalance, .terms, .refund, .cancel])
    #expect(mate.badge == "待合并发货" && !mate.isOverdue)
    #expect(mate.info.contains("给 示例委托人"))
    #expect(mate.actions.contains(.ship) && !mate.actions.contains(.receive))
    let due = try #require(TradeLedger.shipping(waiting, today: "2027-02-10").first { $0.sale.id == held.sale.id })
    #expect(due.isOverdue && due.overdueHint == "约定的尾款日到了，可以联系买家")

    let summary = TradeLedger.shippingSummary(waiting, today: "2027-02-10")
    #expect(summary.shipCount == 1 && summary.balanceCount == 1 && summary.dueCount == 1)
    #expect(summary.dueLabel == "1 笔尾款到期")
    #expect(summary.countLabel.contains(" 笔待确认收货 · 1 笔待发货 · 1 笔等尾款"))
    #expect(summary.owed == 225)   // 110，加上委托交付还需收的 115
    #expect(summary.overdueCount == summary.sentCount)

    let shipped = try fixture.snapshot("shipped")
    let merged = TradeLedger.card(for: try fixture.sale(after: "merged-delivery"), in: shipped, today: "2026-12-16")
    #expect(merged.sale.isMerged && merged.waitDays == 2)
    let sent = try #require(TradeLedger.shipping(shipped, today: "2026-12-16").first { $0.sale.id == mate.sale.id })
    #expect(sent.badge == "已 2 天" && !sent.isOverdue)
    #expect(sent.info.contains("\(LedgerDate.day("2026-12-14"))合并发出"))
    #expect(sent.sale.postage?.decimal == 10)
}

@Test @MainActor func progressRequestsMatchAcceptedServerBytes() throws {
    let fixture = try TradeFixture()
    let waiting = try fixture.snapshot("waiting")
    let person = try #require(try fixture.sale(after: "terms").buyer)

    let copy = try #require(try copyNamed("whats-going-on", fixture, waiting))
    let sale = SaleFormModel(records: [copy], snapshot: waiting, today: "2026-12-12")
    sale.setPrice("150", for: copy.id!)
    sale.draft.progress.awaitingShip = true
    sale.draft.progress.deposit = "200"
    #expect(sale.issues.map(\.message) == ["定金不能超过成交价"])
    sale.draft.progress.deposit = "40"
    sale.draft.progress.due = "2027-02-10"
    try expectBytes(sale.save(), fixture, "deposit-sale")

    let terms = SaleTermsModel(sale: try fixture.sale(after: "plain-sale"), title: "专辑")
    #expect(!terms.edited && terms.draft.shippedDate == "2026-12-05")
    terms.draft.awaitingShip = true
    terms.draft.buyer = person.personID
    try expectBytes(terms.save(), fixture, "terms")

    let pay = SaleConfirmationModel(action: .payBalance, sale: try fixture.sale(after: "deposit-sale"), today: "2027-02-10")
    try expectBytes(pay.save(), fixture, "pay-balance")

    let ship = SaleShipModel(sale: try fixture.sale(after: "pay-balance"), snapshot: waiting, title: "专辑", today: "2027-02-11")
    #expect(ship.mates.isEmpty && !ship.edited)
    ship.postage = "8"
    let shipping = try ship.save()
    try expectBytes(shipping, fixture, "ship")
    let id = try #require(ship.sale.id)
    #expect(TradeRequestTarget(path: shipping.path, body: shipping.body) == .sales([id]))
}

@Test @MainActor func deliveryShipsWaitingSalesOfTheSameCustomer() throws {
    let fixture = try TradeFixture()
    let waiting = try fixture.snapshot("waiting")
    let mate = try fixture.sale(after: "terms")
    let person = try #require(mate.buyer)
    let copy = try #require(try copyNamed("frengers", fixture, waiting))
    let model = SaleFormModel(records: [copy], snapshot: waiting, today: "2026-12-14", delivery: person)
    #expect(model.showsMates && model.together == [mate])
    model.setPrice("100", for: copy.id!)
    model.setFee("20", for: .postage)
    // 整包 20 元分给两张，这一单只算 10 元。
    #expect(model.preview(isOnline: true)?.net == 90)
    let result = try model.save()
    let mateID = try #require(mate.id)
    try expectBytes(result, fixture, "merged-delivery")
    #expect(TradeRequestTarget(path: result.path, body: result.body)?.saleIDs == [mateID])
    model.chosen = []
    #expect(model.preview(isOnline: true)?.net == 80)
    model.draft.progress.awaitingShip = true
    #expect(!model.showsMates)
}

@Test @MainActor func deliveryPricesFollowDeposits() throws {
    let fixture = try TradeFixture()
    let snapshot = try fixture.snapshot()
    let id = try fixture.id("meddle")
    let copy = try #require(snapshot.records.map(Record.init).first { $0.id == id })
    let model = SaleFormModel(records: [copy], snapshot: snapshot, delivery: .init(personID: "p", name: "客户"), paid: [id: "20.00"])
    #expect(model.issues.isEmpty && model.settledPrice(id) == "20.00" && model.total == 20)
    model.switchCurrency(to: .jpy)
    #expect(model.draft.currency == .cny)
    model.reopenPrice(id)
    model.setPrice("100", for: id)
    #expect(model.settledPrice(id) == nil && model.total == 100)
    let open = SaleFormModel(records: [copy], snapshot: snapshot, delivery: .init(personID: "p", name: "客户"))
    #expect(open.settledPrice(id) == nil && !open.issues.isEmpty && !open.locksCurrency)
}
