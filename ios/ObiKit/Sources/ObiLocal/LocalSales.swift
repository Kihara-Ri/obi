// 记录售出、修改费用与售后。对照 storage.py 的 sell、update_sale、sale_action。
import Foundation
import ObiCore

extension LocalStore {
    static let shared = [("fees", "平台扣费"), ("postage", "寄出运费"), ("packing", "打包费")]
    static let done: JSONValue = .object([JSONMember("ok", .bool(true))])

    private func salePrices(_ value: JSONValue?, _ ids: [String]) throws -> [Decimal]? {
        guard let value, value != .null else { return nil }
        guard let prices = LocalRow(value), prices.keys == Set(ids) else { throw LocalRuleError.invalid("请为每张专辑填写成交价") }
        return try ids.map { try LocalMoney.required(prices[$0], "成交价") }
    }

    private func saleQuote(_ currency: String, _ date: String, needed: Bool, saved: LocalRow? = nil) throws -> LocalRow? {
        try ensure(["CNY", "JPY"].contains(currency), "币种不支持")
        guard currency == "JPY", needed else { return saved }
        try ensure(date <= clock.today, "未来日期汇率未知，不能自动折算日元金额")
        let quote = try saved ?? self.quote(date)
        try ensure(LocalRates.isBasis(quote, date), "暂无可靠汇率，无法折算日元金额；可直接填人民币金额")
        return quote
    }

    /// 写入一项金额及逐件分摊。日元原币与人民币各自分摊，合计都等于整单。
    func setAmount(_ sale: inout LocalRow, _ key: String, _ original: Decimal, _ quote: LocalRow?, _ weights: [Decimal]? = nil) throws {
        var items = sale[rows: "items"]
        let currency = sale["currency"].truthy ? sale.text("currency") : "CNY", yen = currency == "JPY"
        let cny = try yuan(original, currency, quote, date: sale.text("date"))
        let weights = weights ?? Array(repeating: 1, count: items.count)
        sale[key] = LocalMoney.json(cny)
        let shares = try LocalMoney.allocate(cny, weights)
        let originals = yen ? try LocalMoney.allocate(original, weights) : shares
        if yen { sale[key + "Original"] = LocalMoney.json(original) }
        for index in items.indices {
            items[index][key] = .string(shares[index])
            if yen { items[index][key + "Original"] = .string(originals[index]) }
        }
        sale[rows: "items"] = items
    }

    func setReturnPostage(_ sale: inout LocalRow, _ value: Decimal) throws {
        var items = sale[rows: "items"]
        sale.remove("returnPostage")
        for index in items.indices { items[index].remove("returnPostage") }
        if value != 0 {
            sale["returnPostage"] = LocalMoney.json(value)
            for (index, share) in try LocalMoney.even(value, items.count).enumerated() {
                items[index]["returnPostage"] = .string(share)
            }
        }
        sale[rows: "items"] = items
    }

    func sell(_ body: LocalRow) throws -> JSONValue {
        try requireModule("trading")
        let ids = body.uniqueIDs("ids")
        try ensure(!ids.isEmpty, "请选择要出售的专辑")
        let currency = body["currency"].truthy ? body.text("currency") : "CNY"
        let prices = try salePrices(body["prices"], ids)
        let gross = try prices?.reduce(0, +) ?? LocalMoney.required(body["gross"], "成交价")
        let charges = try Self.shared.map { ($0.0, try LocalMoney.required(body[$0.0] ?? .int(0), $0.1)) }
        let date = try LocalDay.clean(body["date"], "售出日期")
        try ensure([nil, .null, .string("shipping")].contains(body["status"]), "售出后需买家确认收货才到账")
        let address = body.text("address").stripped
        try ensure(address.pyLength <= 500, "地址过长")
        let quote = try saleQuote(currency, date, needed: gross != 0 || charges.contains { $0.1 != 0 })
        var records = try ids.map { try get(.records, .string($0)) }
        try ensure(records.allSatisfy { ["overseas", "domestic"].contains($0.status) }, "其中有专辑不能出售，请刷新列表")
        var sale: LocalRow = ["id": .string(newID()), "date": .string(date), "status": .string("shipping"), "receivedDate": .string(""),
                              "currency": .string(currency), "address": .string(address), "note": .string(body.text("note")),
                              "channel": .string(body.has("channel") ? body.text("channel") : "闲鱼"),
                              "orderId": .string(body.text("orderId")), "createdAt": .string(stamp)]
        sale[rows: "items"] = ids.map { ["recordId": .string($0), "refund": .string("0.00")] }
        try setAmount(&sale, "gross", gross, quote, prices)
        for (key, value) in charges { try setAmount(&sale, key, value, quote) }
        if currency == "JPY", let quote { sale["rateQuote"] = quote.json }
        for index in records.indices {
            records[index]["previousStatus"] = records[index]["status"]
            records[index].merge(["status": .string("shipping"), "saleId": .string(sale.id)])
            records[index].bump()
            try put(.records, records[index])
        }
        try audit("记录售出", sale)
        if let person = body["reservation"], person != .null {
            let (name, deposit) = try deliver(person.stringValue ?? "", records: Set(ids), sale: sale.id)
            sale["reservation"] = LocalRow(dictionaryLiteral: ("personId", person), ("name", .string(name)), ("deposit", .string(deposit))).json
            try audit("预定交付", ["saleId": .string(sale.id), "personId": person])
        }
        try startProgress(&sale, body)
        return LocalRow(dictionaryLiteral: ("id", .string(sale.id))).json
    }

    func updateSale(_ body: LocalRow) throws -> JSONValue {
        try requireModule("trading")
        var sale = try get(.sales, body["id"])
        let old = sale
        try ensure(["shipping", "complete"].contains(sale.status), "只有售出中或已确认收货的销售单能修改费用")
        let currency = sale["currency"].truthy ? sale.text("currency") : "CNY", yen = currency == "JPY"
        let suffix = yen ? "Original" : ""
        var changes: [(String, Decimal, [Decimal]?)] = []
        for (key, label) in Self.shared where body.has(key) {
            let value = try LocalMoney.required(body[key], label)
            let previous = sale[key + suffix] ?? (yen && key != "packing" ? nil : .string("0"))
            if let previous, LocalMoney.stored(previous) == value { continue }
            changes.append((key, value, nil))
        }
        let items = sale[rows: "items"]
        if let prices = try salePrices(body["prices"], items.map { $0.text("recordId") }) {
            let current = items.map { LocalMoney.stored($0["gross" + suffix].truthy ? $0["gross" + suffix] : $0["gross"]) }
            if prices != current {
                try ensure(!sale.has("xianyuOrder"), "闲鱼同步的订单成交价以订单为准，不能修改")
                changes.append(("gross", prices.reduce(0, +), prices))
            }
        }
        let date = sale.text("date")
        let saved = LocalRow(sale["rateQuote"]).flatMap { LocalRates.isBasis($0, date) ? $0 : nil }
        let quote = try saleQuote(currency, date, needed: !changes.isEmpty, saved: saved)
        for (key, value, weights) in changes { try setAmount(&sale, key, value, quote, weights) }
        if changes.contains(where: { $0.0 == "gross" }) { try SaleProgressRules.check(sale) }
        if !changes.isEmpty, yen, let quote { sale["rateQuote"] = quote.json }
        try put(.sales, sale)
        try audit("修改销售费用", ["before": old.json, "after": sale.json])
        return Self.done
    }
}
