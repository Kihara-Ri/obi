// 核对名称匹配与复制文案，对照 web/src/core/reservations.ts 和 web/src/forms/ReserveItemHead.tsx。
import Foundation
import ObiCore
import ObiReserve
import Testing

@Test func normalizesOnlyWebMatchCharacters() {
    #expect(ReserveRules.normalized(" ＡＢＣ・It's – （Live）【1】 ") == "abcitslive1")
    #expect(ReserveRules.normalized("AC/DC & A+B") == "ac/dc&a+b")
}

@Test func copiesTheExactSearchOrder() {
    #expect(ReserveRules.query(title: "The Dark Side", artist: "Pink Floyd") == "Pink Floyd The Dark Side CD")
    #expect(ReserveRules.query(title: "東京", artist: "") == "東京 CD")
}

@Test func draftDetailsIncludeOriginalAmountsAndAvailableMetadata() throws {
    let raw = try JSONValue(data: Data(#"""
        {"id":"sample","price":"120","buyPostage":"12","currency":"CNY","location":"测试",
         "date":"2026-12-11","catalogNumber":"TEST-001","barcode":"4900000000014",
         "condition":"良好","wantedFor":"样本客户","via":"MCP · 样本"}
        """#.utf8))
    let draft = try #require(PurchaseDraft(raw))
    #expect(draft.details == "为样本客户找的 · ¥120.00 + 运费 ¥12.00 · 测试 · 买入日期 \(LedgerDate.day("2026-12-11")) · 唱片编号 TEST-001 · 条码 4900000000014 · 良好 · MCP · 样本")

    let yen = try JSONValue(data: Data(#"{"id":"yen","currency":"JPY","price":"2800.5","buyPostage":"300"}"#.utf8))
    #expect(PurchaseDraft(yen)?.details == "JP¥2,801 + 运费 JP¥300")
    let missingPrice = try JSONValue(data: Data(#"{"id":"empty","currency":"CNY"}"#.utf8))
    #expect(PurchaseDraft(missingPrice)?.details == "")
}

@Test func itemActionsDistinguishWantedFoundAndLinkedCopies() throws {
    func target(status: String, associated: Bool, mine: Bool = false) throws -> ReserveTarget {
        let item = try #require(ReserveItem(.object([
            .init("id", .string("item")), .init("status", .string(status)),
            .init("recordId", associated ? .string("copy") : .null),
        ])))
        return mine ? ReserveTarget(mine: item) : ReserveTarget(personID: "person", orderID: "order", name: "客户", item: item)
    }

    let wanted = try target(status: "wanted", associated: false)
    #expect(wanted.item.canDelete)
    #expect(ReservePresentation.itemConfirmation(wanted) == "删除这条预定？")
    #expect(ReservePresentation.pendingIntakeTitle(wanted) == nil)

    let found = try target(status: "found", associated: false)
    #expect(!found.item.canDelete && found.item.canUnlink)
    #expect(ReservePresentation.pendingIntakeTitle(found) == "已找到，还没入库")
    #expect(ReservePresentation.unlinkLabel(found) == "还没找到")

    let linked = try target(status: "found", associated: true)
    #expect(!linked.item.canDelete && linked.item.canUnlink)
    #expect(ReservePresentation.pendingIntakeTitle(linked) == nil)
    #expect(ReservePresentation.unlinkLabel(linked) == "不是这张")

    let mine = try target(status: "wanted", associated: false, mine: true)
    #expect(ReservePresentation.itemConfirmation(mine) == "从想要清单里删除这张？")
}

@Test func holdsNameTheCustomerAndWhetherDepositIsPaid() throws {
    let settings = try JSONValue(data: Data(#"""
        {"reservations-v1":{"revision":1,"mine":[{"id":"m","status":"found","recordId":"mine"}],"people":[{"id":"p","name":"样本客户","orders":[
          {"id":"a","items":[{"id":"1","status":"found","recordId":"paid","deposit":"32.00"},{"id":"2","status":"found","recordId":"unpaid"},
            {"id":"3","status":"found"},{"id":"4","status":"delivered","recordId":"done"}]},
          {"id":"b","deposit":"50.00","items":[{"id":"5","status":"found","recordId":"whole"}]},
          {"id":"c","deposit":"50.00","depositSaleId":"s","items":[{"id":"6","status":"found","recordId":"used"}]}]}]}}
        """#.utf8))
    let holds = ReserveLedger(settings: settings).holds
    #expect(holds.mapValues(\.paid) == ["paid": true, "unpaid": false, "whole": true, "used": false])
    #expect(holds["paid"]?.title == "已预定 · 样本客户")
    #expect(holds["unpaid"]?.depositTitle == "定金未结")
}

@Test func deliveryPricesSkipUnsetAndLegacyDeposits() throws {
    func item(_ id: String, _ deposit: String?) -> JSONValue {
        .object([.init("id", .string("i" + id)), .init("status", .string("found")), .init("title", .string(id)),
                 .init("artist", .string("")), .init("recordId", .string(id))] + (deposit.map { [.init("deposit", .string($0))] } ?? []))
    }
    func order(_ id: String, _ legacy: String, _ items: [JSONValue], sale: String? = nil) -> JSONValue {
        .object([.init("id", .string(id)), .init("createdAt", .string("")), .init("due", .string("")), .init("note", .string("")),
                 .init("deposit", .string(legacy)), .init("items", .array(items))] + (sale.map { [.init("depositSaleId", .string($0))] } ?? []))
    }
    let person = try #require(ReservePerson(.object([
        .init("id", .string("p")), .init("name", .string("客户")), .init("note", .string("")), .init("createdAt", .string("")),
        .init("orders", .array([order("1", "0.00", [item("a", "20.00"), item("b", nil), item("c", "0.00")]),
                                order("2", "95.00", [item("d", "10.00")]), order("3", "95.00", [item("e", "8.00")], sale: "s")])),
    ])))
    let copies = ["a", "b", "c", "d", "e"].map { Record(.object([.init("id", .string($0)), .init("status", .string("domestic"))])) }
    let delivery = try #require(ReserveDelivery(person, records: copies))
    #expect(delivery.prices == ["a": "20.00", "e": "8.00"])
    #expect(delivery.deposit == 133)
}
