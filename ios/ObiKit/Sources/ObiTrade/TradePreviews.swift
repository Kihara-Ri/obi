// 仅为在线表单移植 web/src/forms/{SaleForm,SaleCostsForm}.tsx 的展示公式，入账金额由 storage.py 计算。
import Foundation
import ObiCore

/// 在线表单的人民币预览，报价或成本缺失时相应金额为 nil。
public struct SalePreview: Equatable, Sendable {
    /// 整单成交折合人民币。
    public let gross: Decimal?
    /// 预计到手，扣去整单的三项费用。
    public let net: Decimal?
    /// 成本齐全且开启买入模块时显示利润。
    public let profit: Decimal?
    /// 是否显示「成本待补」。
    public let hasUnknownCosts: Bool
}

enum TradePreviews {
    static func creation(draft: SaleDraft, records: [Record], isOnline: Bool,
                         quote: TradeRateQuote?, showsProfit: Bool) -> SalePreview? {
        guard isOnline else { return nil }
        let rate = matchingRate(quote, on: draft.date)
        let gross = draft.total(for: records.map { $0.id ?? "" }).flatMap {
            convert($0, currency: draft.currency, rate: rate)
        }
        let fees = SaleFees.Field.allCases.map { field in
            TradeRules.decimal(draft.effectiveCosts[field]).flatMap { convert($0, currency: draft.currency, rate: rate) }
        }
        let net = gross.flatMap { value in sum(fees).map { value - $0 } }
        let recordCosts = records.map { $0.cost?.decimal }
        let unknown = showsProfit && recordCosts.contains(nil)
        let profit = showsProfit ? net.flatMap { value in sum(recordCosts).map { TradeRules.rounded(value - $0, scale: 2) } } : nil
        return SalePreview(gross: gross, net: net, profit: profit, hasUnknownCosts: unknown)
    }

    static func update(sale: Sale, costs: SaleFees, originalCosts: SaleFees, prices: [String: String],
                       originalPrices: [String: String], snapshot: LedgerSnapshot,
                       isOnline: Bool, quote: TradeRateQuote?) -> SalePreview? {
        guard isOnline else { return nil }
        let items = sale.items ?? []
        let currency = sale.currency ?? .cny
        let frozen = TradeRateQuote(sale.json["rateQuote"])
        let rate = matchingRate(frozen ?? quote, on: sale.date)
        func updated(_ value: String?, was: String?, cny: Decimal?) -> Decimal? {
            guard let amount = value.flatMap(TradeRules.decimal) else { return nil }
            if amount == was.flatMap(TradeRules.decimal) { return cny }
            return currency == .cny ? amount : rate.map { amount * $0 / 100 }
        }
        let gross = sum(items.map { item in
            guard let id = item.recordId else { return nil }
            return updated(prices[id], was: originalPrices[id], cny: item.gross?.decimal)
        })
        let fees = sum([
            updated(costs.fees, was: originalCosts.fees, cny: sale.fees?.decimal),
            updated(costs.postage, was: originalCosts.postage, cny: sale.postage?.decimal ?? 0),
            updated(costs.packing, was: originalCosts.packing, cny: sale.packing?.decimal ?? 0),
        ])
        let net = gross.flatMap { value in fees.map { value - $0 } }
        let showsProfit = (snapshot.modules.map(Modules.init)?.acquisition ?? true)
        let recordCosts = TradeLedger.details(of: sale, in: snapshot).map { $0.record?.cost?.decimal }
        let unknown = showsProfit && (items.contains { $0.profit == nil } || recordCosts.contains(nil))
        let profit = showsProfit && !unknown ? net.flatMap { value in sum(recordCosts).map { value - $0 } } : nil
        return SalePreview(gross: gross, net: net, profit: profit, hasUnknownCosts: unknown)
    }

    private static func matchingRate(_ quote: TradeRateQuote?, on date: String?) -> Decimal? {
        guard let quote, quote.requestedDate == date, quote.status != "future",
              let rate = quote.rate?.decimal, rate > 0 else { return nil }
        return rate
    }

    private static func convert(_ amount: Decimal, currency: Currency, rate: Decimal?) -> Decimal? {
        if currency == .cny || amount == 0 { return amount }
        return rate.map { amount * $0 / 100 }
    }
}

func sum(_ amounts: [Decimal?]) -> Decimal? {
    let known = amounts.compactMap { $0 }
    guard known.count == amounts.count else { return nil }
    return known.reduce(0, +)
}
