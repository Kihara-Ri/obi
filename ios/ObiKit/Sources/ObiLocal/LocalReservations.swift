// 委托的写操作、交付与买入草稿关联。对照 domain_reservation_ops.py 与 storage.py 的 change_reservations。
import Foundation
import ObiCore

extension LocalStore {
    private static let fields: [String: Set<String>] = [
        "save_person": ["person"], "delete_person": ["personId"], "new_order": ["customer", "order", "items"],
        "save_order": ["personId", "order"], "delete_order": ["personId", "orderId"],
        "save_item": ["personId", "orderId", "item"], "add_items": ["personId", "orderId", "items"],
        "delete_item": ["personId", "itemId"], "found": ["personId", "itemId", "recordId"], "unlink": ["personId", "itemId"],
    ]
    private static let personal: Set = ["save_item", "add_items", "delete_item", "found", "unlink"]

    func book() throws -> ReservationBook { ReservationBook(try meta(ReservationRules.key)) }

    @discardableResult
    func save(_ book: ReservationBook) throws -> LocalRow {
        var doc = book.doc
        doc.bump()
        try setMeta(ReservationRules.key, doc.json)
        return doc
    }

    func checkNotReserved(_ id: String) throws {
        if let name = try book().reservedBy(id) { throw LocalRuleError.invalid("这张专辑是「\(name)」的预定，不能上架") }
    }

    func changeReservations(_ body: LocalRow) throws -> JSONValue {
        guard let expected = body["expectedRevision"]?.intValue, expected >= 0 else {
            throw LocalRuleError.invalid("请提供有效的预定单版本")
        }
        try requireModule("trading")
        var book = try book()
        let before = book.doc.revision
        guard before == expected else { throw LocalRuleError.conflict("预定单已在其他设备修改，请刷新后重试") }
        let action = body.text("action")
        guard let wanted = Self.fields[action], body.keys == wanted.union(["action", "expectedRevision"]) else {
            throw LocalRuleError.invalid("预定操作或字段不正确")
        }
        let label = try apply(action, body, to: &book)
        if action == "found", !body["recordId"].blank {
            let row = try get(.records, body["recordId"])
            try ensure(["overseas", "domestic", "transit"].contains(row.status), "只有库存或在途的专辑能记为已找到")
            try ensure(!row["listed"].truthy || body.text("personId") == ReservationBook.me, "这张专辑已上架，请先下架再记为预定")
        }
        let doc = try save(book)
        try audit(label, ["request": body.json, "beforeRevision": .int(before), "afterRevision": .int(doc.revision)])
        var reply: LocalRow = ["ok": .bool(true)]
        reply.merge(doc)
        return reply.json
    }

    private func newItem(_ raw: LocalRow, mine: Bool = false) throws -> LocalRow {
        var item = try ReservationRules.item(raw, id: newID())
        if mine {
            for (key, _) in ReservationRules.moneyFields { item.remove(key) }
        }
        try ReservationRules.checkPrice(item)
        return item
    }

    private func apply(_ action: String, _ body: LocalRow, to book: inout ReservationBook) throws -> String {
        if action == "new_order" { return try newOrder(body, in: &book) }
        if action == "save_person" {
            let raw = LocalRow(body["person"]) ?? [:]
            guard raw["id"].truthy else {
                book.doc[rows: "people"].append(try ReservationRules.person(raw, id: newID(), createdAt: stamp))
                return "新增客户"
            }
            let clean = try ReservationRules.person(raw, id: raw.id, createdAt: "")
            try book.withPerson(raw.id) { person in for key in ["name", "note"] { person[key] = clean[key] } }
            return "修改客户"
        }
        let id = body.text("personId"), mine = id == ReservationBook.me && Self.personal.contains(action)
        try ensure(mine || id != ReservationBook.me, "客户不存在，请刷新后重试")
        let limit = mine ? ReservationRules.mineLimit : ReservationRules.limit
        if action == "delete_person" {
            try book.withPerson(id) { try ensure(!$0[rows: "orders"].contains(where: ReservationBook.delivered), "已有交付记录，不能删除这位客户") }
            book.doc[rows: "people"].removeAll { $0.id == id }
            return "删除客户"
        }
        if action == "found", !body["recordId"].blank {
            try ensure(body.text("recordId").isRecordID, "副本编号不正确")
        }
        let linked = book.linkedIDs
        return try book.withPerson(id) { person in
            switch action {
            case "save_order":
                try saveOrder(LocalRow(body["order"]) ?? [:], in: &person)
                return "修改委托"
            case "delete_order":
                try ReservationBook.withOrder(&person, body.text("orderId")) {
                    try ensure(!ReservationBook.delivered($0), "这次委托已有交付记录，不能删除")
                }
                person[rows: "orders"].removeAll { $0.id == body.text("orderId") }
                return "删除委托"
            case "add_items":
                let items = try ReservationRules.list(body["items"], "委托里的专辑")
                try ReservationBook.withOrder(&person, body.text("orderId")) { order in
                    try ensure(!items.isEmpty, "请至少选一张专辑")
                    try ensure(order[rows: "items"].count + items.count <= limit, "专辑过多")
                    order[rows: "items"] += try items.map { try newItem($0, mine: mine) }
                }
                return "新增\(mine ? "想要的专辑" : "预定条目") \(items.count) 张"
            case "save_item":
                let raw = LocalRow(body["item"]) ?? [:]
                guard raw["id"].truthy else {
                    try ReservationBook.withOrder(&person, body.text("orderId")) { order in
                        try ensure(order[rows: "items"].count < limit, "专辑过多")
                        order[rows: "items"].append(try newItem(raw, mine: mine))
                    }
                    return "新增预定条目"
                }
                try ReservationBook.withItem(&person, raw.id) { old in
                    var item = old
                    let clean = try ReservationRules.item(raw, id: raw.id)
                    for key in ["artist", "title", "requirement", "note"] { item[key] = clean[key] }
                    if !mine {
                        let sent = ReservationRules.moneyFields.map(\.0).filter { raw.has($0) }
                        try ReservationRules.setMoney(&item, Dictionary(uniqueKeysWithValues: sent.map { ($0, raw[$0]) }))
                    }
                    return item
                }
                return "修改预定条目"
            default:
                try ReservationBook.withItem(&person, body.text("itemId")) { try Self.move($0, action, body["recordId"], linked) }
                return ["delete_item": "删除预定条目", "unlink": "取消预定关联"][action] ?? (mine ? "想要的专辑已入手" : "预定已找到")
            }
        }
    }

    static func move(_ old: LocalRow, _ action: String, _ record: JSONValue?, _ linked: Set<String>) throws -> LocalRow? {
        var item = old
        switch action {
        case "delete_item":
            try ensure(item.status != "delivered", "已交付的条目不能删除")
            return nil
        case "unlink":
            try ensure(item.status == "found", "只有已找到的条目能取消关联")
            item["status"] = .string("wanted")
            if item["recordId"].truthy { item["lastRecordId"] = item["recordId"] }
            item.remove("recordId")
        default:
            let record = record.blank ? nil : record?.stringValue
            try ensure(item.status != "delivered" && !item["recordId"].truthy && !(item.status == "found" && record == nil),
                       "这条预定已经找到，请刷新后重试")
            if let record { try ensure(!linked.contains(record), "这张专辑已关联到其他预定") }
            item["status"] = .string("found")
            item.remove("lastRecordId")
            if let record { item["recordId"] = .string(record) }
        }
        return item
    }

    private func newOrder(_ body: LocalRow, in book: inout ReservationBook) throws -> String {
        let customer = LocalRow(body["customer"]) ?? [:]
        let items = try ReservationRules.list(body["items"], "委托里的专辑")
        try ensure(!items.isEmpty, "请至少填一张要找的专辑")
        var id = customer.text("id")
        if !customer["id"].truthy {
            // 沿用同名客户也占用一个编号，之后各条的编号才与服务器重放时一致。
            let fresh = newID()
            let name = try ReservationRules.text(customer["name"], "称呼", 60, required: true)
            if let found = book.doc[rows: "people"].first(where: { $0.text("name").same(name) }) { id = found.id }
            else {
                id = fresh
                book.doc[rows: "people"].append(try ReservationRules.person(["name": .string(name)], id: id, createdAt: stamp))
            }
        }
        return try book.withPerson(id) { person in
            try ensure(person[rows: "orders"].count < ReservationRules.limit, "委托过多")
            var order = try ReservationRules.order(LocalRow(body["order"]) ?? [:], id: newID(), createdAt: stamp)
            order[rows: "items"] = try items.map { try newItem($0) }
            person[rows: "orders"].append(order)
            return "新委托（\(person.text("name"))）"
        }
    }

    private func saveOrder(_ raw: LocalRow, in person: inout LocalRow) throws {
        try ReservationBook.withOrder(&person, raw.text("id")) { order in
            let clean = try ReservationRules.order(raw, id: order.id, createdAt: "")
            for key in order["depositSaleId"].truthy ? ["due", "note"] : ["due", "note", "deposit"] { order[key] = clean[key] }
            let deposits = raw["deposits"] ?? .object([])
            guard let changes = LocalRow(deposits), changes.members.count <= ReservationRules.limit else {
                throw LocalRuleError.invalid("定金格式不正确")
            }
            var items = order[rows: "items"]
            for change in changes.members {
                guard let index = items.firstIndex(where: { $0.id == change.key }) else {
                    throw LocalRuleError.invalid("预定条目不存在，请刷新后重试")
                }
                try ReservationRules.setMoney(&items[index], ["deposit": change.value])
            }
            order[rows: "items"] = items
        }
    }
}
