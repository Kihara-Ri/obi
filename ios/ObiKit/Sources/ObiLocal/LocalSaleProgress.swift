// 售出单的定金、尾款、发货与合并发货。对照 domain_sale_progress.py 和 storage.py 的 _ship_sales（D-075）。
import Foundation
import ObiCore

/// 只改销售单上的可选字段。没有这些字段的旧单按款项已清、已经发出处理。
enum SaleProgressRules {
    static let fields = ["deposit", "due", "balancePaid", "awaitingShip", "shippedDate", "buyer"]

    static func deposit(_ sale: LocalRow) -> Decimal {
        LocalMoney.stored(sale["deposit"].truthy ? sale["deposit"] : sale["reservation"]?["deposit"])
    }

    /// 还没收到的尾款。没有定金或尾款已收时为 0。
    static func owed(_ sale: LocalRow) -> Decimal {
        let held = deposit(sale)
        return held == 0 || sale["balancePaid"].truthy ? 0 : max(0, LocalMoney.stored(sale["gross"]) - held)
    }

    static func customer(_ sale: LocalRow) -> String? {
        (sale["buyer"].truthy ? sale["buyer"] : sale["reservation"])?["personId"]?.stringValue
    }

    /// 按给出的字段修改，没给的不动。
    static func setTerms(_ sale: inout LocalRow, _ body: LocalRow, name: (String) throws -> String) throws {
        var waiting: Bool?
        if let value = body["awaitingShip"] {
            guard case .bool(let flag) = value else { throw LocalRuleError.invalid("发货状态不正确") }
            waiting = flag
        }
        let reserved = sale["reservation"].truthy
        try ensure(!reserved || !body["deposit"].truthy && !body["buyer"].truthy, "委托交付的定金和客户以委托为准")
        if let value = body["deposit"], !reserved {
            let amount = Decimal(LocalMoney.cents(try LocalMoney.required(value == .null || !Optional(value).truthy ? .int(0) : value, "定金"))) / 100
            try ensure(amount == 0 || isYuan(sale), "日元交易暂不支持记定金")
            try ensure(amount <= LocalMoney.stored(sale["gross"]), "定金不能超过成交价")
            sale["deposit"] = amount == 0 ? nil : LocalMoney.json(amount)
        }
        for (key, label) in [("due", "尾款日期"), ("balancePaid", "收到尾款日期")] where body.has(key) {
            let date = try LocalDay.clean(body[key], label, optional: true)
            sale[key] = date.isEmpty ? nil : .string(date)
        }
        if deposit(sale) == 0 { sale.remove("due", "balancePaid") }
        if let value = body["buyer"], !reserved {
            sale["buyer"] = Optional(value).truthy
                ? LocalRow(dictionaryLiteral: ("personId", value), ("name", .string(try name(value.stringValue ?? "")))).json : nil
        }
        if waiting == true {
            sale["awaitingShip"] = .bool(true)
            sale.remove("shippedDate", "shipGroup")
        } else if waiting == false {
            let date = try LocalDay.clean(body["shippedDate"], "发货日期", optional: true)
            try ensure(!sale["awaitingShip"].truthy || !date.isEmpty, "请填写发货日期")
            if !date.isEmpty, date != sale.text("shippedDate") {
                try markShipped(&sale, date)
                sale.remove("shipGroup")
            }
            sale.remove("awaitingShip")
        }
    }

    static func markShipped(_ sale: inout LocalRow, _ date: String) throws {
        try ensure(date >= sale.text("date"), "发货日期不能早于售出日期")
        sale["shippedDate"] = .string(date)
        sale.remove("awaitingShip")
    }

    static func payBalance(_ sale: inout LocalRow, _ value: JSONValue?) throws {
        try ensure(owed(sale) != 0, "这笔交易没有待收的尾款")
        let date = try LocalDay.clean(value, "收到尾款日期")
        try ensure(date >= sale.text("date"), "收到尾款的日期不能早于售出日期")
        sale["balancePaid"] = .string(date)
    }

    /// 确认收货即到账，尾款一并记为收到。
    static func settle(_ sale: inout LocalRow) {
        if owed(sale) != 0 { sale["balancePaid"] = sale["receivedDate"] }
        sale.remove("awaitingShip")
    }

    /// 改成交价后核对。
    static func check(_ sale: LocalRow) throws {
        try ensure(LocalMoney.stored(sale["deposit"]) <= LocalMoney.stored(sale["gross"]), "定金不能超过成交价")
    }

    static func isYuan(_ sale: LocalRow) -> Bool { !sale["currency"].truthy || sale.text("currency") == "CNY" }
}

extension LocalStore {
    func customerName(_ id: String) throws -> String {
        guard let person = try book().doc[rows: "people"].first(where: { $0.id == id }) else {
            throw LocalRuleError.invalid("客户不存在，请刷新后重试")
        }
        return person.text("name")
    }

    /// 记录售出时一并填写的进度。带上其他交易时，先记成待发货再一起发出。
    func startProgress(_ sale: inout LocalRow, _ body: LocalRow) throws {
        var terms = LocalRow(body.members.filter { SaleProgressRules.fields.contains($0.key) })
        let mates = body["shipWith"]?.arrayValues?.compactMap(\.stringValue) ?? []
        if !mates.isEmpty { terms["awaitingShip"] = .bool(true) }
        if !terms.members.isEmpty { try SaleProgressRules.setTerms(&sale, terms, name: customerName) }
        try put(.sales, sale)
        guard !mates.isEmpty else { return }
        let postage = try mates.reduce(LocalMoney.stored(sale["postage"])) { try $0 + LocalMoney.stored(get(.sales, .string($1))["postage"]) }
        try shipSales([sale.id] + mates.filter { $0 != sale.id }, date: body["shippedDate"].truthy ? body["shippedDate"] : sale["date"],
                      postage: LocalMoney.json(postage))
    }

    /// 登记发货。给了运费就当作整个包裹的运费，按张数分到各单。
    func shipSales(_ ids: [String], date: JSONValue?, postage: JSONValue?) throws {
        try ensure(!ids.isEmpty, "请选择要发货的交易")
        var seen = Set<String>()
        let before = try ids.filter { seen.insert($0).inserted }.map { try get(.sales, .string($0)) }
        var sales = before
        let group = newID()   // 单独发货也占一个编号，与服务器的推导顺序一致。
        try ensure(sales.allSatisfy { $0.status == "shipping" && $0["awaitingShip"].truthy }, "其中有交易不是待发货，请刷新后重试")
        let customers = Set(sales.map(SaleProgressRules.customer))
        try ensure(sales.count == 1 || customers.count == 1 && customers.first??.isEmpty == false, "只有同一位客户的交易能合并发货")
        let date = try LocalDay.clean(date, "发货日期")
        for index in sales.indices { try SaleProgressRules.markShipped(&sales[index], date) }
        if !postage.blank {
            let total = try LocalMoney.required(postage, "寄出运费")
            try ensure(sales.allSatisfy(SaleProgressRules.isYuan), "日元交易的运费请在「修改费用」里填写")
            let shares = try LocalMoney.allocate(total, sales.map { Decimal($0[rows: "items"].count) })
            for index in sales.indices { try setAmount(&sales[index], "postage", LocalMoney.parse(shares[index]) ?? 0, nil) }
        }
        for index in sales.indices {
            sales[index]["shipGroup"] = sales.count > 1 ? .string(group) : nil
            try put(.sales, sales[index])
            try audit("销售 ship", ["before": before[index].json, "after": sales[index].json])
        }
    }
}
