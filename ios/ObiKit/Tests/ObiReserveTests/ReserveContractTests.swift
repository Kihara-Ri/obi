// 核对委托与草稿请求的生产路由样例，对照 web/src/core/{reservations,purchase-drafts}.ts。
import Foundation
import ObiCore
import ObiReserve
import Testing

private struct Fixture {
    let cases: [JSONValue]

    init() throws {
        let url = try #require(Bundle.module.url(forResource: "reservations", withExtension: "json", subdirectory: "Fixtures"))
        cases = try #require(JSONValue(data: Data(contentsOf: url))["cases"]?.arrayValues)
    }

    func get(_ name: String) throws -> JSONValue {
        try #require(cases.first { $0["name"]?.stringValue == name })
    }

    func ledger(_ name: String, key: String = "after") throws -> ReserveLedger {
        let row = try get(name)
        return ReserveLedger(settings: try #require(row[key]))
    }

    func assertRequest(_ action: ReserveAction, _ name: String) throws {
        let row = try get(name)
        let revision = try ledger(name, key: "before").revision
        let expected = try #require(row["request"]?.stringValue)
        let request = try action.request(revision: revision)
        #expect(request.path == row["path"]?.stringValue)
        #expect(request.body == Data(expected.utf8))
    }
}

@Test func allReservationActionsMatchProductionRequests() throws {
    let fixture = try Fixture()
    let doc = try fixture.ledger("new_order")
    let person = try #require(doc.people.first)
    let order = try #require(person.orders.first)
    let red = try #require(doc.targets.first)
    let other = try #require(doc.targets.last)
    var create = ReserveOrderInput(order)
    create.legacy = "10"
    let redInput = ReserveAlbumInput(red.item)
    var newRed = redInput
    newRed.deposit = "20"
    try fixture.assertRequest(.newOrder(.named("样本客户"), create, [newRed, ReserveAlbumInput(other.item)]), "new_order")
    try fixture.assertRequest(.savePerson(id: person.id, name: "样本客户 A", note: "样本备注"), "save_person")

    var editOrder = ReserveOrderInput(order)
    editOrder.due = "2026-12-19"
    editOrder.note = ""
    editOrder.deposits[red.id] = "21.50"
    try fixture.assertRequest(.saveOrder(personID: person.id, orderID: order.id, editOrder), "save_order")
    var editItem = ReserveAlbumInput(other.item)
    editItem.requirement = "初回限定"
    try fixture.assertRequest(.saveItem(other, editItem), "save_item")
    try fixture.assertRequest(.found(red, recordID: nil), "found_without_copy")
    try fixture.assertRequest(.unlink(red), "unlink_without_copy")
    let found = try fixture.ledger("found")
    let recordID = try #require(found.targets.first?.item.recordID)
    try fixture.assertRequest(.found(red, recordID: recordID), "found")
    try fixture.assertRequest(.unlink(red), "unlink")
    try fixture.assertRequest(.deleteItem(other), "delete_item")

    var mine = ReserveAlbumInput()
    mine.title = "The Dark Side of the Moon"
    mine.artist = "Pink Floyd"
    mine.deposit = "12"
    try fixture.assertRequest(.addItems(personID: "me", orderID: "me", [mine, ReserveAlbumInput()]), "add_items")
    let spare = try #require(fixture.ledger("new_for_existing").people.first?.orders.last)
    try fixture.assertRequest(.deleteOrder(personID: person.id, orderID: spare.id), "delete_order")
    let removed = try #require(fixture.ledger("new_other").people.last)
    try fixture.assertRequest(.deletePerson(id: removed.id), "delete_person")
}

@Test func lockAndDepositRulesReadServerEvidence() throws {
    let fixture = try Fixture()
    let initial = try #require(fixture.ledger("new_order").people.first?.orders.first)
    #expect(initial.canDelete)
    #expect(ReserveDeposits(initial).unset == 1)
    #expect(ReserveDeposits(initial).perCopy == 20)
    #expect(ReserveDeposits(initial).legacy == 10)
    #expect(ReserveDeposits(initial).used == 0)

    let associated = try fixture.ledger("found")
    let readyPerson = try #require(associated.people.first)
    let received = try #require(readyPerson.items.first?.recordID)
    func copy(_ status: String) -> Record {
        Record(.object([.init("id", .string(received)), .init("status", .string(status))]))
    }
    #expect(ReserveDelivery(readyPerson, records: [copy("transit")]) == nil)
    let delivery = try #require(ReserveDelivery(readyPerson, records: [copy("overseas")]))
    #expect(delivery.deposit == Decimal(string: "31.50"))
    #expect(ReserveDelivery(readyPerson, records: [copy("domestic")], only: [received]) == delivery)
    #expect(ReserveDelivery(readyPerson, records: [copy("domestic")], only: ["other"]) == nil)
    #expect(associated.delivery(for: [received], records: [copy("domestic")]) == delivery)
    #expect(associated.delivery(for: [received, "other"], records: [copy("domestic")]) == nil)
    #expect(delivery.line(gross: 135) == "已收定金 ¥31.50，还需收 ¥103.50")
    #expect(delivery.line(gross: 20) == "已收定金 ¥31.50，不用再收款")
    #expect(delivery.prices.isEmpty)

    let completed = try #require(fixture.ledger("deliver").people.first)
    let order = try #require(completed.completedOrders.first)
    let item = try #require(order.items.first)
    #expect(item.isLocked && !item.canEditCredits && !item.canUnlink && !item.canDelete)
    #expect(!order.canDelete && !completed.canDelete)
    #expect(ReserveDeposits(order).used == Decimal(string: "31.50"))
    #expect(ReserveDeposits(order).unset == 0)
}

@Test func draftMoneyAndDiscardBodyComeFromTheWire() throws {
    let row = try Fixture().get("discard_draft")
    let input = try #require(row["before"]?["purchase-drafts-v1"]?["drafts"]?[0])
    let draft = try #require(PurchaseDraft(input))
    #expect(draft.quote == "JP¥1,800")
    #expect(draft.buyPostage == nil)
    let missing = try #require(PurchaseDraft(.object([.init("id", .string("draft")), .init("currency", .string("CNY"))])))
    #expect(missing.price == nil && missing.quote == nil)
    let expected = try #require(row["request"]?.stringValue)
    #expect(try ReserveRequest.discard(draft.id).body == Data(expected.utf8))
    #expect(try ReserveRequest.discard(draft.id).path == row["path"]?.stringValue)
}
