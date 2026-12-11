// 验证想要和委托的确认语、匹配优先级及副本选择，对照 web/src/forms/{ReservationForms,ReserveFound}.tsx。
import Foundation
import ObiCore
import ObiReserve
import Testing

private func exampleReserve() throws -> ReserveLedger {
    let json = #"""
        {"reservations-v1":{"revision":7,"mine":[
          {"id":"mine-1","title":"Red","artist":"","status":"wanted"}],
         "people":[
           {"id":"late","name":"甲","createdAt":"2026-12-11","orders":[
             {"id":"late-1","due":"2027-01-02","items":[{"id":"item-1","title":"ＲＥＤ！","artist":"King Crimson",
              "requirement":"初回限定","status":"found"}]}]},
           {"id":"early","name":"乙","createdAt":"2026-12-12","orders":[
             {"id":"early-1","due":"2026-12-15","items":[{"id":"item-2","title":"Islands","artist":"King Crimson",
              "status":"wanted","lastRecordId":"old"}]}]}]}}
        """#
    return ReserveLedger(settings: try JSONValue(data: Data(json.utf8)))
}

@Test func reserveCustomersSortByUpcomingDueAndUseWebConfirmations() throws {
    let ledger = try exampleReserve()
    #expect(ledger.customers.map(\.id) == ["early", "late"])
    let person = try #require(ledger.customers.first)
    let order = try #require(person.orders.first)
    #expect(ReservePresentation.personConfirmation(person) == "删除客户「乙」？1 次委托、1 张专辑的记录一并删除，已入库的专辑不受影响。")
    #expect(ReservePresentation.orderConfirmation(order) == "删除这次委托？其中 1 张专辑的记录一并删除，已入库的专辑不受影响。")
    let mine = try #require(ledger.mine.first)
    #expect(ReservePresentation.itemConfirmation(ReserveTarget(mine: mine)) == "从想要清单里删除这张？")
}

@Test func reserveOrdinaryEntryPrefersCustomerIncludingFoundWithoutCopy() throws {
    let ledger = try exampleReserve()
    let matched = try #require(ReserveRules.match(in: ledger, title: "red", artist: "King Crimson"))
    #expect(matched.personID == "late")
    #expect(matched.matchMessage == "甲预定了这张\n预定：ＲＥＤ！ — King Crimson · 初回限定")
    #expect(ReserveRules.match(in: ledger, title: "Red", artist: "Other")?.isMine == true)
    #expect(ReserveRules.match(in: ledger, title: "Red II", artist: "King Crimson") == nil)
}

@Test func reserveCopyPickerPrioritizesPreviousAndSkipsListedOrUnavailableCopies() throws {
    let ledger = try exampleReserve()
    let target = try #require(ledger.targets.first { $0.id == "item-2" })
    func copy(_ id: String, title: String, status: String = "domestic", listed: Bool = false) -> Record {
        Record(.object([.init("id", .string(id)), .init("title", .string(title)), .init("artist", .string("King Crimson")),
                        .init("status", .string(status)), .init("listed", .bool(listed))]))
    }
    let candidates = [copy("other", title: "Red"), copy("exact", title: "Islands", status: "transit"),
                      copy("old", title: "Lizard"), copy("listed", title: "Islands", listed: true),
                      copy("sold", title: "Islands", status: "sold")]
    let matches = ReserveRules.stockMatches(in: ledger, records: candidates, item: target.item)
    #expect(matches.compactMap(\.id) == ["old", "exact", "other"])
    #expect(ReserveRules.preselectedCopy(in: matches, item: target.item) == "old")
    #expect(ReserveRules.preselectedCopy(in: [candidates[0]], item: target.item) == nil)
}
