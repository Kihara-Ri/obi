// 界面读取的整份账本，附派生的成本、利润与汇率。对照 storage.py 的 state。
import Foundation
import ObiCore

struct LocalState {
    var records: [LocalRow]
    var sales: [LocalRow]
    var shipments: [LocalRow]
    var audit: [JSONValue]
    var settings: LocalRow
    var modules: LocalRow
    var rateService: JSONValue

    private static func list(_ rows: [LocalRow]) -> JSONValue { .array(rows.map(\.json)) }

    /// 与增量接口同形的整份响应。
    func changes(cursor: String, version: Int) -> JSONValue {
        let none = JSONValue.array([])
        return LocalRow(dictionaryLiteral:
            ("epoch", .string("local")), ("version", .int(version)), ("cursor", .string(cursor)), ("reset", .bool(true)),
            ("put", .object([.init("records", Self.list(records)), .init("sales", Self.list(sales)), .init("shipments", Self.list(shipments))])),
            ("drop", .object([.init("records", none), .init("sales", none), .init("shipments", none)])),
            ("settings", settings.json), ("modules", modules.json), ("audit", .array(audit)), ("rateService", rateService),
            ("service", .object([.init("login", .bool(false)), .init("version", .string("本机")), .init("backup", .object([]))]))).json
    }
}

extension LocalStore {
    static let settingKeys = [SettingRules.showcaseKey, ReservationRules.key, LocalStore.draftKey]

    func state() throws -> LocalState {
        var records = try rows(.records), sales = try rows(.sales)
        let shipments = try rows(.shipments), pending = shipments.filter(LocalRates.isPending)
        try applyListingOrder(&records)
        try attachMoves(&records)
        let unpriced = Set(pending.flatMap { $0[rows: "items"].map { $0.text("recordId") } })
        var quotes: [String: LocalRow] = [:], costs: [String: Decimal] = [:]
        func usesYen(_ row: LocalRow) -> Bool {
            row.text("currency") == "JPY" && row["date"].truthy && row["actual"].blank
        }
        for row in records where usesYen(row) && !row["price"].blank && quotes[row.text("date")] == nil {
            quotes[row.text("date")] = try quote(row.text("date"))
        }
        for index in records.indices {
            let row = records[index], day = row.text("date"), yen = usesYen(row)
            let quote = yen ? quotes[day] : nil
            let rate = quote.flatMap { $0["rate"].truthy ? $0.text("rate") : nil }
            if let rate { records[index]["rate"] = .string(rate) }
            let cost = unpriced.contains(row.id) ? nil : LocalMoney.cost(row, rate: rate.flatMap(LocalMoney.parse))
            costs[row.id] = cost
            records[index]["cost"] = cost.map(LocalMoney.json) ?? .null
            let buy = unpriced.contains(row.id) ? LocalMoney.cost(row, rate: rate.flatMap(LocalMoney.parse)) : nil
            if let buy { records[index]["buyCost"] = LocalMoney.json(buy) } else { records[index].remove("buyCost") }
            if let quote { records[index]["rateQuote"] = quote.json }
            if let item = ListingRules.itemID(row) { records[index]["xianyuItemId"] = .string(item) }
            records[index].remove("original", "listingPreparation")
        }
        for index in sales.indices {
            let sale = sales[index], residual = sale.status == "returned" || sale["unshipped"].truthy
            sales[index][rows: "items"] = sale[rows: "items"].map { item in
                var item = item
                let net = LocalMoney.stored(item["gross"]) - ["fees", "postage", "packing", "refund", "returnPostage"]
                    .reduce(Decimal()) { $0 + LocalMoney.stored(item[$1]) }
                let profit = residual ? net : costs[item.text("recordId")].map { net - $0 }
                item["net"] = LocalMoney.json(net)
                item["profit"] = profit.map(LocalMoney.json) ?? .null
                // 收货后才退款：留下退款前的到手与利润，到账当月按它计。
                if sale["receivedDate"].truthy, ["returned", "refunded"].contains(sale.status) {
                    let before = net + LocalMoney.stored(item["refund"]) + LocalMoney.stored(item["returnPostage"])
                    item["netBefore"] = LocalMoney.json(before)
                    item["profitBefore"] = costs[item.text("recordId")].map { LocalMoney.json(before - $0) } ?? .null
                }
                return item
            }
        }
        let today = clock.today
        let needed = quotes.filter { $0.value.status == "pending" }.map(\.key) + pending.map { $0.text("date") }.filter { $0 <= today }
        let settings = LocalRow(try Self.settingKeys.compactMap { key in try meta(key).map { JSONMember(key, $0) } })
        return LocalState(records: records, sales: sales, shipments: shipments, audit: try recentAudit(), settings: settings,
                          modules: try moduleState(empty: records.isEmpty && sales.isEmpty && shipments.isEmpty),
                          rateService: rateStatus(needed: Set(needed).sorted()))
    }

    private func moduleState(empty: Bool) throws -> LocalRow {
        let configured = try meta("modules-v1") != nil
        return ["enabled": try modules().json, "configured": .bool(configured),
                "startPage": try meta("start-page-v1") ?? .string("domestic"), "needsSetup": .bool(!configured && empty)]
    }

    /// 上架先后由操作记录推出。从服务器留下的副本沿用当时的顺序，之后重新上架的排在后面。
    private func applyListingOrder(_ records: inout [LocalRow]) throws {
        var pending = Set(records.filter { $0["listed"].truthy }.map(\.id))
        for index in records.indices { records[index].remove("listingOrder", "xianyuItemId") }
        guard !pending.isEmpty else { return }
        let seed = try local("listing-seed")
        var dated: [(String, Int, String)] = []
        for (id, at, data) in try listingEvents(after: seed?["audit"]?.intValue ?? 0) {
            guard let event = LocalRow(try JSONValue(data: Data(data.utf8))), !(event["before"]?["listed"]).truthy,
                  pending.remove(event.id) != nil else { continue }
            dated.append((at, id, event.id))
            if pending.isEmpty { break }
        }
        let kept = pending.compactMap { id in seed?["order"]?[id]?.intValue.map { ($0, id) } }.sorted { $0.0 < $1.0 }.map(\.1)
        let order = kept + dated.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
        let rank = Dictionary(order.enumerated().map { ($1, $0 + 1) }) { $1 }
        for index in records.indices {
            if let place = rank[records[index].id] { records[index]["listingOrder"] = .int(place) }
        }
    }
}
