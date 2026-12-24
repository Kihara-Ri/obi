// 运费、打包费和关税的折算与分摊。对照 financial_rates.py 与 storage.py 的 _split_shipment。
import Foundation
import ObiCore

struct ShipmentMoney {
    struct Charge: Equatable { var currency: String; var amount: Decimal }
    static let names = [("cost", "currency", "运费"), ("packing", "packingCurrency", "打包费"), ("duty", "dutyCurrency", "关税")]

    var charges: [String: Charge] = [:]
    var reprice = false
    /// 发货日还没有可靠汇率，先只记原币。
    var pending = false
    /// 日元部分已经入账，只补录人民币费用。
    var keepYen = false
    var quote: LocalRow?

    static func read(before: LocalRow?, body: LocalRow) throws -> (when: String, ShipmentMoney) {
        let old = before ?? [:]
        let when = try LocalDay.clean(body["date"] ?? old["date"], "发货日期")
        let freight = body["currency"].truthy ? body.text("currency") : old["currency"].truthy ? old.text("currency") : "CNY"
        var money = ShipmentMoney()
        money.reprice = before == nil
        for (key, unit, label) in names {
            let currency = (body[unit] ?? old[unit])?.stringValue ?? (key == "duty" ? "CNY" : freight)
            try ensure(["CNY", "JPY"].contains(currency), "币种不支持")
            let stored = old[key + "Original"].truthy ? old[key + "Original"]! : old[key].truthy ? old[key]! : .int(0)
            money.charges[key] = Charge(currency: currency, amount: try LocalMoney.required(body[key] ?? stored, label))
            if body.has(key) || body.has(unit) || currency == "JPY" && when != old.text("date") { money.reprice = true }
        }
        return (when, money)
    }

    static func prepare(_ store: LocalStore, before: LocalRow?, body: LocalRow) throws -> ShipmentMoney {
        var (when, money) = try read(before: before, body: body)
        let yen = money.charges.values.contains { $0.currency == "JPY" && $0.amount != 0 }
        guard yen, money.reprice else { return money }
        if let before, !before["ratePending"].truthy, when == before.text("date") {
            let old = try read(before: before, body: [:]).1.charges
            if money.charges.allSatisfy({ $1.currency != "JPY" || $1.amount == 0 || old[$0] == $1 }) {
                money.quote = LocalRow(before["rateQuote"])
                money.keepYen = true
                return money
            }
        }
        if when > store.clock.today { money.pending = true; return money }
        let quote = try store.quote(when)
        let ready = LocalRates.isBasis(quote, when) && (quote.text("quoteDate") == when || quote["provisional"] != .bool(true))
        if before?["ratePending"].truthy == true, when == before?.text("date"), !ready { money.pending = true; return money }
        try ensure(LocalRates.isBasis(quote, when), "暂无可靠汇率，无法折算日元金额；可直接填人民币金额")
        money.quote = quote
        return money
    }
}

extension LocalStore {
    /// 折算人民币。没有可靠汇率时拒绝，不用 0 代替。
    func yuan(_ amount: Decimal, _ currency: String, _ quote: LocalRow?, date: String, label: String = "金额") throws -> Decimal {
        if currency == "CNY" || amount == 0 { return amount }
        guard let quote, LocalRates.isBasis(quote, date), let rate = LocalMoney.parse(quote.text("rate")) else {
            throw LocalRuleError.invalid("暂无可靠汇率，无法折算日元\(label)；可直接填人民币金额")
        }
        return amount * rate / 100
    }

    /// 三项分别按张数平摊，每张副本的额外费用随之调整。
    func split(_ package: inout LocalRow, money: ShipmentMoney, reprice: Bool, bump: Bool = true) throws {
        var items = package[rows: "items"]
        let pending = reprice ? money.pending : package["ratePending"].truthy
        package["ratePending"] = pending ? .bool(true) : nil
        if reprice { package["rateQuote"] = money.quote?.json }
        var shares = Array(repeating: LocalRow(), count: items.count)
        for (key, unit, label) in ShipmentMoney.names {
            let charge = money.charges[key]!
            if key == "packing", charge.currency == package.text("currency") { package[unit] = nil }
            else if key == "duty", charge.amount == 0, charge.currency == "CNY" {
                package.remove("duty", "dutyOriginal", "dutyCurrency")
                continue
            } else { package[unit] = .string(charge.currency) }
            if reprice, !(money.keepYen && charge.currency == "JPY" && charge.amount != 0) {
                package[key] = pending ? .null : LocalMoney.json(try yuan(charge.amount, charge.currency, money.quote,
                                                                         date: package.text("date"), label: label))
            }
            let original = charge.currency == "JPY" || pending
            package[key + "Original"] = original ? LocalMoney.json(charge.amount) : nil
            let name = key == "cost" ? "fee" : key
            let raw = try LocalMoney.even(charge.amount, items.count)
            let converted = pending ? nil : try LocalMoney.even(LocalMoney.stored(package[key]), items.count)
            for index in items.indices {
                shares[index][name] = converted.map { .string($0[index]) } ?? .null
                shares[index][name + "Original"] = .string(raw[index])
            }
        }
        for index in items.indices {
            var row = try get(.records, items[index]["recordId"])
            row["fees"] = LocalMoney.json(LocalMoney.stored(row["fees"]) - LocalMoney.shipShare(items[index]) + LocalMoney.shipShare(shares[index]))
            if bump { row.bump() }
            try put(.records, row)
            items[index].remove("duty", "dutyOriginal")
            items[index].merge(shares[index])
        }
        package[rows: "items"] = items
    }

    /// 等汇率的包裹到价后入账。不推进副本版本：服务器重放时会直接按到价折算，两边版本要一致。
    func settleShipments() throws {
        for var package in try rows(.shipments) where LocalRates.isPending(package) && package.text("date") <= clock.today {
            let date = package.text("date"), quote = try quote(date)
            guard LocalRates.isBasis(quote, date), quote.text("quoteDate") == date || quote["provisional"] != .bool(true) else { continue }
            var money = try ShipmentMoney.read(before: package, body: [:]).1
            money.quote = quote
            let old = package
            try split(&package, money: money, reprice: true, bump: false)
            try put(.shipments, package)
            try audit("修改运输", ["before": old.json, "after": package.json])
        }
    }
}
