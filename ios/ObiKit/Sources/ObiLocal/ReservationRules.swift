// 委托与想要清单的字段校验。对照 domain_reservations.py。
import Foundation
import ObiCore

enum ReservationRules {
    static let key = "reservations-v1"
    static let limit = 200
    static let mineLimit = 1000

    static func text(_ value: JSONValue?, _ label: String, _ limit: Int, required: Bool = false) throws -> String {
        let raw = value == nil || value == .null ? "" : value?.stringValue
        guard let raw, raw.pyLength <= limit else { throw LocalRuleError.invalid("\(label)无效或过长") }
        try ensure(!required || !raw.stripped.isEmpty, "请填写\(label)")
        return raw.stripped
    }

    /// 条目上的金额字段，对照 domain_reservation_money.py。
    static let moneyFields = [("price", "价格"), ("deposit", "定金"), ("postage", "寄出运费"), ("packing", "包装费")]

    /// 只改 values 里出现的键（空 = 去掉）；已交付的不再改。
    static func setMoney(_ item: inout LocalRow, _ values: [String: JSONValue?]) throws {
        guard item.status != "delivered" else { return }
        for (key, label) in moneyFields {
            guard let value = values[key] else { continue }
            item[key] = try deposit(value, label).map(JSONValue.string)
        }
        try checkPrice(item)
    }

    static func checkPrice(_ item: LocalRow) throws {
        guard item.has("price"), let price = LocalMoney.parse(item["price"].pythonText) else { return }
        let paid = LocalMoney.parse(item["deposit"].pythonText) ?? 0
        try ensure(paid <= price, "定金不能超过价格")
    }

    static func deposit(_ value: JSONValue?, _ label: String = "定金") throws -> String? {
        if value.blank { return nil }
        guard let amount = LocalMoney.parse(value.pythonText), amount >= 0, amount <= 10_000_000 else {
            throw LocalRuleError.invalid("\(label)不是有效金额")
        }
        // 服务器的 quantize 用银行家舍入。
        var input = amount, output = Decimal()
        NSDecimalRound(&output, &input, 2, .bankers)
        return LocalMoney.text(output)
    }

    /// 新条目。选自资料库的专辑带编号、来源与封面，手动填写的没有。
    static func item(_ raw: LocalRow, id: String) throws -> LocalRow {
        let title = try text(raw["title"], "专辑名", 200), artist = try text(raw["artist"], "艺人", 200)
        try ensure(!title.isEmpty || !artist.isEmpty, "请至少填写专辑名或艺人")
        var item: LocalRow = ["id": .string(id), "artist": .string(artist), "title": .string(title),
                              "requirement": .string(try text(raw["requirement"], "版本要求", 200)),
                              "note": .string(try text(raw["note"], "备注", 500)), "status": .string("wanted")]
        item.merge(try album(raw))
        let via = try text(raw["via"], "来源", 80)
        if !via.isEmpty { item["via"] = .string(via) }
        for (key, label) in moneyFields {
            if let amount = try deposit(raw[key], label) { item[key] = .string(amount) }
        }
        return item
    }

    private static func album(_ raw: LocalRow) throws -> LocalRow {
        let source = raw["source"].truthy ? raw.text("source") : ""
        try ensure(["", "musicbrainz", "discogs"].contains(source), "专辑来源不正确")
        var cover = try text(raw["cover"], "封面地址", 500)
        try ensure(cover.isEmpty || cover.hasPrefix("https://"), "封面地址不正确")
        let id = try text(raw["albumId"], "专辑编号", 64), year = try text(raw["year"], "年份", 10)
        if [source, cover, id, year].allSatisfy(\.isEmpty) { return LocalRow() }
        if source == "musicbrainz", id.isMBID {
            let archive = "https://coverartarchive.org/release-group/\(id)/front-250"
            if cover.isEmpty { cover = archive }
            try ensure(!cover.contains("coverartarchive.org") || cover == archive, "专辑封面与编号不一致")
        } else {
            try ensure(source == "discogs" && id.matches("discogs-m[1-9][0-9]{0,9}"), "专辑编号与来源不一致")
        }
        try ensure(year.isEmpty || year.matches("[0-9]{4}"), "专辑年份不正确")
        let fields = [("albumId", id), ("source", source), ("year", year), ("cover", cover)]
        return LocalRow(fields.filter { !$0.1.isEmpty }.map { JSONMember($0.0, .string($0.1)) })
    }

    static func order(_ raw: LocalRow, id: String, createdAt: String) throws -> LocalRow {
        let due = try text(raw["due"], "约定日期", 10)
        try ensure(due.isEmpty || due.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"), "约定日期格式不正确")
        return ["id": .string(id), "createdAt": .string(createdAt), "due": .string(due),
                "deposit": .string(try deposit(raw["deposit"]) ?? "0.00"), "note": .string(try text(raw["note"], "备注", 500)),
                "items": .array([])]
    }

    static func person(_ raw: LocalRow, id: String, createdAt: String) throws -> LocalRow {
        ["id": .string(id), "name": .string(try text(raw["name"], "称呼", 60, required: true)),
         "note": .string(try text(raw["note"], "备注", 500)), "createdAt": .string(createdAt), "orders": .array([])]
    }

    static func list(_ value: JSONValue?, _ label: String) throws -> [LocalRow] {
        guard let items = value?.arrayValues, items.count <= limit else { throw LocalRuleError.invalid("\(label)过多") }
        return items.map { LocalRow($0) ?? [:] }
    }
}

/// 委托清单的一份可改副本。自己想要的清单与客户委托共用条目操作。
struct ReservationBook {
    static let me = "me"
    var doc: LocalRow

    init(_ stored: JSONValue?) {
        doc = LocalRow(stored) ?? ["revision": .int(0), "mine": .array([]), "people": .array([])]
        if !doc.has("mine") { doc["mine"] = .array([]) }
    }

    /// 所有条目，附归属的客户（自己想要的为 nil）。
    var entries: [(person: LocalRow?, item: LocalRow)] {
        doc[rows: "mine"].map { (nil, $0) } + doc[rows: "people"].flatMap { person in
            person[rows: "orders"].flatMap { $0[rows: "items"] }.map { (person, $0) }
        }
    }

    var linkedIDs: Set<String> { Set(entries.compactMap { $0.item["recordId"].truthy ? $0.item.text("recordId") : nil }) }

    func reservedBy(_ record: String) -> String? {
        entries.first { $0.person != nil && $0.item.status == "found" && $0.item.text("recordId") == record }?.person?.text("name")
    }

    /// 修改一位客户；`me` 时把想要清单包成一次委托。
    mutating func withPerson<Value>(_ id: String, _ change: (inout LocalRow) throws -> Value) throws -> Value {
        if id == Self.me {
            var owner: LocalRow = ["id": .string(id), "name": .string("我")]
            owner[rows: "orders"] = [["id": .string(id), "items": doc["mine"]!]]
            let value = try change(&owner)
            doc["mine"] = owner[rows: "orders"][0]["items"]
            return value
        }
        var people = doc[rows: "people"]
        guard let index = people.firstIndex(where: { $0.id == id }) else { throw LocalRuleError.invalid("客户不存在，请刷新后重试") }
        let value = try change(&people[index])
        doc[rows: "people"] = people
        return value
    }

    static func withOrder<Value>(_ person: inout LocalRow, _ id: String, _ change: (inout LocalRow) throws -> Value) throws -> Value {
        var orders = person[rows: "orders"]
        guard let index = orders.firstIndex(where: { $0.id == id }) else { throw LocalRuleError.invalid("委托不存在，请刷新后重试") }
        let value = try change(&orders[index])
        person[rows: "orders"] = orders
        return value
    }

    /// 按编号改一条，返回 nil 即删除。
    static func withItem(_ person: inout LocalRow, _ id: String, _ change: (LocalRow) throws -> LocalRow?) throws {
        var orders = person[rows: "orders"]
        for index in orders.indices {
            var items = orders[index][rows: "items"]
            guard let position = items.firstIndex(where: { $0.id == id }) else { continue }
            if let item = try change(items[position]) { items[position] = item } else { items.remove(at: position) }
            orders[index][rows: "items"] = items
            person[rows: "orders"] = orders
            return
        }
        throw LocalRuleError.invalid("预定条目不存在，请刷新后重试")
    }

    static func delivered(_ order: LocalRow) -> Bool {
        order["depositSaleId"].truthy || order[rows: "items"].contains { $0.status == "delivered" }
    }
}
