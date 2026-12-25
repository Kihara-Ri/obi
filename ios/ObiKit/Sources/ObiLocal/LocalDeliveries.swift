// 委托交付、撤销与买入草稿。对照 storage.py 的 _deliver、_take_draft、_link_found。
import Foundation
import ObiCore

extension LocalStore {
    // MARK: 交付与草稿

    /// 记录售出时交付这位客户已找到的专辑，返回称呼与抵扣的定金合计。
    func deliver(_ personID: String, records: Set<String>, sale: String) throws -> (name: String, deposit: String) {
        var book = try book(), used = Decimal(), hit = false
        try ensure(personID != ReservationBook.me, "客户不存在，请刷新后重试")
        let name = try book.withPerson(personID) { person in
            var orders = person[rows: "orders"]
            for index in orders.indices {
                var items = orders[index][rows: "items"], delivered = false
                for at in items.indices where items[at].status == "found" && records.contains(items[at].text("recordId")) {
                    items[at].merge(["status": .string("delivered"), "saleId": .string(sale)])
                    used += LocalMoney.stored(items[at]["deposit"])
                    delivered = true
                }
                guard delivered else { continue }
                hit = true
                orders[index][rows: "items"] = items
                let whole = LocalMoney.stored(orders[index]["deposit"])
                if !orders[index]["depositSaleId"].truthy, whole > 0 {
                    orders[index]["depositSaleId"] = .string(sale)
                    used += whole
                }
            }
            person[rows: "orders"] = orders
            return person.text("name")
        }
        try ensure(hit, "这笔售出里没有这位客户已找到的专辑")
        try save(book)
        return (name, LocalMoney.text(used))
    }

    /// 撤销销售时，本单交付的条目回到已找到，定金回到未抵扣。
    func undeliver(_ sale: String) throws {
        var book = try book(), changed = false
        for person in book.doc[rows: "people"] {
            try book.withPerson(person.id) { person in
                var orders = person[rows: "orders"]
                for index in orders.indices {
                    var items = orders[index][rows: "items"]
                    for at in items.indices where items[at].status == "delivered" && items[at].text("saleId") == sale {
                        items[at]["status"] = .string("found")
                        items[at].remove("saleId")
                        changed = true
                    }
                    orders[index][rows: "items"] = items
                    if orders[index].text("depositSaleId") == sale { orders[index].remove("depositSaleId"); changed = true }
                }
                person[rows: "orders"] = orders
            }
        }
        if changed { try save(book) }
    }

    static let draftKey = "purchase-drafts-v1"

    func takeDraft(_ id: String) throws -> LocalRow {
        var doc = LocalRow(try meta(Self.draftKey)) ?? [:]
        let drafts = doc[rows: "drafts"]
        guard let draft = drafts.first(where: { $0.id == id }) else {
            throw LocalRuleError.conflict("这张买入草稿已经入账或被丢弃，请关闭表单")
        }
        doc[rows: "drafts"] = drafts.filter { $0.id != id }
        try setMeta(Self.draftKey, doc.json)
        return draft
    }

    func discardDraft(_ body: LocalRow) throws -> JSONValue {
        guard let id = body["id"]?.stringValue, !id.isEmpty else { throw LocalRuleError.invalid("缺少草稿编号") }
        var doc = LocalRow(try meta(Self.draftKey)) ?? [:]
        let drafts = doc[rows: "drafts"], kept = drafts.filter { $0.id != id }
        if kept.count != drafts.count {
            doc[rows: "drafts"] = kept
            try setMeta(Self.draftKey, doc.json)
            try audit("丢弃买入草稿", ["id": .string(id)])
        }
        return LocalRow(dictionaryLiteral: ("ok", .bool(true)), ("pending", .int(kept.count))).json
    }

    /// 草稿为委托而买：那条若还在待找，入账时一并记为已找到。
    func linkFound(_ itemID: String, record: String) throws {
        guard try modules()["trading"] == .bool(true) else { return }
        var book = try book()
        guard let entry = book.entries.first(where: { $0.item.id == itemID }), entry.item.status == "wanted",
              !book.linkedIDs.contains(record) else { return }
        try book.withPerson(entry.person?.id ?? ReservationBook.me) { person in
            try ReservationBook.withItem(&person, itemID) { try Self.move($0, "found", .string(record), []) }
        }
        let before = book.doc.revision
        try save(book)
        try audit(entry.person == nil ? "想要的专辑已入手" : "预定已找到",
                  ["itemId": .string(itemID), "recordId": .string(record), "from": .string("purchaseDraft"),
                   "beforeRevision": .int(before), "afterRevision": .int(before + 1)])
    }
}
