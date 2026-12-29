// 校验网页 form-feedback、SaleForm、SaleCostsForm、ConfirmForm 与 domain.py 的交易约束。
import Foundation
import ObiCore
import ObiTrade
import Testing

@Test(arguments: [
    ("", "请填写此项"), ("-0.01", "请输入不小于 0 的数值"), ("12.345", "请输入符合精度要求的数值"),
    ("金额", "请检查此项的输入"), ("NaN", "请检查此项的输入"),
    ("1000000000.01", "成交价必须在 0 到 10 亿之间"),
])
func singleSalePriceValidation(value: String, message: String) {
    let draft = SaleDraft(prices: ["a": value], date: "2026-12-01")
    #expect(draft.issues(for: ["a"]).first?.field == .price("a"))
    #expect(draft.issues(for: ["a"]).first?.message == message)
    #expect(throws: TradeIssue.self) { try SalePayload.single(recordID: "a", title: "专辑", draft: draft) }
}

@Test func draftRequiresExactPricesValidDateAndBoundedAddress() throws {
    var draft = SaleDraft(prices: ["a": "0", "b": "0.20"], date: "2026-02-29",
                         costs: .init(fees: "-1", postage: "0.111", packing: "1000000001"),
                         address: String(repeating: "町", count: 501))
    #expect(draft.issues(for: []).first?.message == "请选择要出售的专辑")
    #expect(draft.issues(for: ["a", "a"]).first?.message == "请为每张专辑填写成交价")
    #expect(draft.issues(for: ["a"]).first?.field == .selection)
    #expect(draft.issues(for: ["a", "b", "c"]).first?.field == .price("c"))
    #expect(draft.total(for: ["a", "b", "c"]) == nil)
    #expect(draft.total(for: ["a", "b"]) == decimal("0.20"))
    #expect(draft.issues(for: ["a", "b"]).map(\.field) == [.date, .fee(.fees), .fee(.postage), .fee(.packing), .address])
    #expect(draft.issues(for: ["a", "b"])[0].message == "售出日期格式应为 YYYY-MM-DD")
    draft.date = "2028-02-29"
    draft.address = " " + String(repeating: "町", count: 500) + " "
    draft.costs = .init(fees: "", postage: "", packing: "")
    draft.prices = ["a": ".1", "b": "2e-1"]
    #expect(draft.issues(for: ["a", "b"]).isEmpty)
    #expect(draft.total(for: ["a", "b"]) == decimal("0.3"))
    #expect(throws: TradeIssue.self) { try SalePayload.bundle(recordIDs: ["a"], draft: draft) }
    draft.prices = ["a": "0", "b": "1000000000"]
    #expect(draft.issues(for: ["a", "b"]).isEmpty)
    #expect(TradeRules.editedAmount("00024.80") == "24.80")
    #expect(TradeRules.editedAmount("0080.80", integer: true) == "80")
    #expect(TradeRules.editedAmount("") == "0")
    #expect(TradeRules.editedAmount("", zeroOnEmpty: false) == "")
    #expect(TradeRules.today(now: Date(timeIntervalSince1970: 0),
                             timeZone: TimeZone(secondsFromGMT: -8 * 3600)!) == "1969-12-31")
}

@Test @MainActor func saleFormPreservesChannelAndCurrencyEditingRules() throws {
    let fixture = try TradeFixture()
    let copy = try #require(fixture.snapshot().records.map(Record.init).first)
    let model = try SaleFormModel(records: [copy], snapshot: fixture.snapshot(), lastChannel: "旧渠道", today: "2026-12-11")
    let id = try #require(copy.id)
    #expect(model.draft.channel == "旧渠道")
    #expect(model.channels.first == "旧渠道")
    #expect(model.draft.date == "2026-12-11")
    #expect(model.draft.currency == .cny)
    #expect(model.issues.first?.field == .price(id))
    model.setPrice("12.5", for: id)
    model.setFee("1.5", for: .packing)
    model.setCustomChannel(" メルカリ ")
    #expect(model.draft.currency == .jpy)
    #expect(model.draft.prices[id] == "12.5")
    model.setCustomChannel("自定义")
    #expect(model.draft.currency == .jpy)
    #expect(model.channels.prefix(2) == ["旧渠道", "自定义"])
    model.selectChannel("私人")
    #expect(model.draft.currency == .cny)
    #expect(!model.showsPlatformFee)
    #expect(model.channels.last == "私人")
    model.switchCurrency(to: .jpy)
    #expect(model.draft.prices[id] == "13")
    #expect(model.draft.costs.packing == "2")
    model.setPrice("10.5", for: id)
    #expect(model.draft.prices[id] == "10.5")
    #expect(model.issues.isEmpty)
    model.draft.prices[id] = "-1.5"
    model.switchCurrency(to: .jpy)
    #expect(model.draft.prices[id] == "-1")
}

@Test @MainActor func saleCostsKeepsCurrencyLegacyDefaultsAndLocksAgentPrices() throws {
    let fixture = try TradeFixture()
    let paid = try fixture.sale(after: "agent-paid")
    let id = try #require(paid.items?.first?.recordId)
    let syntheticPair = Sale(replacing(paid.json, field: "items", with: .array(
        [try #require(paid.items?.first?.json),
         replacing(try #require(paid.items?.first?.json), field: "recordId", with: .string("other"))]
    )))
    let locked = SaleCostsModel(sale: syntheticPair)
    #expect(!locked.canEditPrices)
    locked.setPrice("999", for: id)
    #expect(locked.prices[id] == "180.00")
    let payload = try SaleCostsPayload.update(sale: syntheticPair, costs: locked.costs, prices: [id: "999"])
    #expect(try JSONValue(data: payload.body)["prices"] == nil)

    let oldSingle = try fixture.sale(after: "private-single")
    let legacy = Sale(replacing(oldSingle.json, field: "packing", with: .null))
    let model = SaleCostsModel(sale: legacy)
    #expect(model.currency == .cny)
    #expect(model.costs.packing == "0")
    #expect(!model.showsPlatformFee)
    model.costs.postage = ""
    #expect(model.issues.first?.message == "请填写此项")
    model.setFee("", for: .postage)
    #expect(model.issues.isEmpty)
    model.costs.fees = "2"
    #expect(model.showsPlatformFee)
    let closed = try SaleCostsModel(sale: fixture.sale(after: "cancel"))
    #expect(closed.issues.first?.message == "只有售出中或已确认收货的销售单能修改费用")
    let bundle = try fixture.sale(after: "bundle")
    let priced = SaleCostsModel(sale: bundle)
    #expect(priced.currency == .jpy)
    #expect(priced.costs.fees == "108")
    priced.setPrice("", for: try fixture.id("meddle"))
    #expect(priced.issues.first?.message == "请填写此项")
    #expect(throws: TradeIssue.self) { try SaleCostsPayload.update(sale: bundle, costs: priced.costs, prices: ["else": "1"]) }
}

@Test @MainActor func confirmationValidatesModeRefundDatesPostageAndLifecycle() throws {
    let fixture = try TradeFixture()
    let sale = try fixture.sale(after: "single")
    let model = SaleConfirmationModel(action: .refund, sale: sale, today: "2026-12-11")
    #expect(model.refund == "150.50")
    #expect(model.date == "2026-12-11")
    #expect(model.mode == nil)
    #expect(model.issues.first?.message == "请先选择退款场景")
    #expect(throws: TradeIssue.self) { try model.save() }
    model.mode = .unshipped
    model.refund = "150.51"
    #expect(model.issues.first?.message == "请输入不大于 150.50 的数值")
    #expect(model.confirmationTitle == "确认退款")
    #expect(!model.showsReturnPostage)
    model.mode = .returned
    model.refund = "0"
    model.returnPostage = "-1"
    model.date = "20261211"
    #expect(model.showsReturnPostage)
    #expect(model.confirmationTitle == "确认退货")
    #expect(model.issues.map(\.field) == [.returnPostage, .date])
    #expect(model.issues.last?.message == "退款日期格式应为 YYYY-MM-DD")
    model.returnPostage = ""
    model.date = "2026-12-11"
    #expect(model.issues.isEmpty)
    let receive = SaleConfirmationModel(action: .receive, sale: sale, today: "")
    #expect(receive.issues.first?.message == "到账日期格式应为 YYYY-MM-DD")
    let complete = try fixture.sale(after: "receive")
    let invalid: [(SaleAction, Sale, String)] = [
        (.receive, complete, "已确认收货，只能修改销售费用或登记退款、退货"),
        (.cancel, try fixture.sale(after: "cancel"), "这笔交易已处理，不能重复操作"),
        (.undoRefund, sale, "只有已退款或已退货的交易能撤销退款"),
        (.returnPostage, sale, "只有已退货的交易能填寄回运费"),
    ]
    for (action, sale, message) in invalid {
        #expect(SaleConfirmationModel(action: action, sale: sale).issues.first?.message == message)
    }
}

@Test @MainActor func receivedSaleRefundsWithoutUnshippedChoice() throws {
    let sale = try TradeFixture().sale(after: "completed-fees")
    #expect(sale.isSettled && sale.allowedActions == [.refund, .editCosts])
    #expect(SaleRefundMode.choices(for: sale).map { $0.title(for: sale) } == ["退货 · 专辑寄回", "仅退款 · 买家留着"])
    let model = SaleConfirmationModel(action: .refund, sale: sale, today: "2026-12-02")
    model.mode = .kept
    #expect(model.refund.isEmpty && !model.showsReturnPostage && model.confirmationTitle == "确认退款")
    model.refund = "20"
    #expect(model.issues.map(\.message) == ["退款日期不能早于到账日期"])
    model.date = "2026-12-03"
    #expect(model.issues.isEmpty)
    model.mode = .returned
    #expect(model.refund == "150.50" && model.showsReturnPostage && model.confirmationTitle == "确认退货")
}

@Test func tradeChannelSuggestionsUseFrequencyAndKeepCustomChoices() throws {
    let channels = ["A", "B", "C", "D", "E", "F", "G", "G", "G", "私人", "私人", ""]
    let sales: [JSONValue] = channels.enumerated().map { index, name in
        .object([JSONMember("id", .string("s\(index)")), JSONMember("channel", .string(name))])
    }
    let snapshot = try TradeFixture.snapshot(records: [], sales: sales, modules: .object([]))
    // 网页先按频次取六项，再去掉其中的私人渠道，最后把固定私人入口放回去。
    #expect(TradeRules.channels(in: snapshot, saved: "F", current: "新渠道")
            == ["F", "新渠道", "G", "A", "B", "C", "D", "私人"])
    #expect(TradeRules.channels(in: snapshot, saved: "A", current: "G") == ["G", "A", "B", "C", "D", "私人"])
}
