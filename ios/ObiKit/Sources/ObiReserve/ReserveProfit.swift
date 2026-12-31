// 委托的价格与毛利（只用于显示），对照 web/src/core/reserve-profit.ts。价格留空 = 按全款，价格就是定金。
// 毛利 = 价格 − 买入成本 − 寄出运费 − 包装费（交付前两项是预估）；利润率 = 毛利 ÷ 价格。
// 交付后改用销售单上的实际数。成本缺失就没有毛利，永不当 0。
import Foundation
import ObiCore

public struct ReserveProfit: Equatable, Sendable {
    public let price: Decimal
    public let profit: Decimal

    public var rate: Decimal? { price > 0 ? profit / price : nil }
    public var line: String {
        ReserveMoneyText.short(profit) + (rate.map { "　" + ReserveMoneyText.percent($0) } ?? "")
    }

    public init(price: Decimal, profit: Decimal) {
        self.price = price
        self.profit = profit
    }

    /// 还没交付的一张：价格或成本还不知道时为 nil。
    public init?(price: Decimal?, cost: Decimal?, postage: Decimal?, packing: Decimal?) {
        guard let price, let cost else { return nil }
        self.init(price: price, profit: price - cost - (postage ?? 0) - (packing ?? 0))
    }

    public init?(_ item: ReserveItem, record: Record?, sales: [JSONValue]) {
        guard item.status == .delivered else {
            self.init(price: item.effectivePrice, cost: record?.cost?.decimal,
                      postage: item.postage?.decimal, packing: item.packing?.decimal)
            return
        }
        let sale = sales.first { $0["id"]?.stringValue != nil && $0["id"]?.stringValue == item.saleID }
        guard let sold = sale?["items"]?.arrayValues?.first(where: { $0["recordId"]?.stringValue == item.recordID }),
              let price = Money(json: sold["gross"]), let profit = Money(json: sold["profit"]) else { return nil }
        self.init(price: price.decimal, profit: profit.decimal)
    }
}

extension ReserveItem {
    public var effectivePrice: Decimal? {
        if let price { return price.decimal }
        guard let paid = deposit?.decimal, paid > 0 else { return nil }
        return paid
    }
}

/// 还没交付的部分：应收、已收定金（含没抵扣的旧版整次定金）、尾款、预计毛利。
public struct ReserveTotals: Equatable, Sendable {
    public private(set) var open = 0
    public private(set) var receivable: Decimal = 0
    public private(set) var deposit: Decimal = 0
    public private(set) var balance: Decimal = 0
    /// 价格和成本都知道的那几张。
    public private(set) var profit: Decimal = 0
    public private(set) var profitPrice: Decimal = 0
    public private(set) var counted = 0
    public private(set) var unpriced = 0
    public private(set) var unknownCost = 0

    public init(_ people: [ReservePerson], record: (String) -> Record?) {
        for order in people.flatMap(\.orders) {
            let legacy = order.depositSaleID == nil ? order.legacyDeposit?.decimal ?? 0 : 0
            var paid = legacy, priced: Decimal = 0
            deposit += legacy
            for item in order.items where !item.isLocked {
                open += 1
                deposit += item.deposit?.decimal ?? 0
                guard let price = item.effectivePrice else { unpriced += 1; continue }
                priced += price
                paid += item.deposit?.decimal ?? 0
                guard let gain = ReserveProfit(item, record: item.recordID.flatMap(record), sales: []) else {
                    unknownCost += 1
                    continue
                }
                profit += gain.profit
                profitPrice += gain.price
                counted += 1
            }
            receivable += priced
            balance += max(0, priced - paid)
        }
    }

    public var profitLine: String {
        counted == 0 ? "—" : ReserveProfit(price: profitPrice, profit: profit).line
    }

    public func note(showsProfit: Bool) -> String {
        [balance > 0 ? "尾款 " + ReserveMoneyText.short(balance) : "",
         unpriced > 0 ? "\(unpriced) 张未定价" : "",
         showsProfit && unknownCost > 0 ? "\(unknownCost) 张成本未定，没算进毛利" : ""]
            .filter { !$0.isEmpty }.joined(separator: "　")
    }
}

public enum ReserveMoneyText {
    /// 摘要里的金额：整数不带 .00。
    public static func short(_ value: Decimal) -> String {
        (value < 0 ? "−" : "") + "¥" + abs(value).formatted(
            .number.locale(Locale(identifier: "zh_CN")).precision(.fractionLength(0...2)))
    }

    /// 与网页 Math.round 同口径。
    public static func percent(_ rate: Decimal) -> String {
        "\(Int((NSDecimalNumber(decimal: rate).doubleValue * 100 + 0.5).rounded(.down)))%"
    }
}
