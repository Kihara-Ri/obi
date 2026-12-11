// 修改整单费用与合单成交价，对照 web/src/forms/SaleCostsForm.tsx 与 storage.py 的 update_sale。
import Foundation
import ObiCore
import Observation

/// 修改销售费用的稳定请求体生成器。
public enum SaleCostsPayload {
    /// 售出中或已收货可改费用，只有非同步合单另外提交逐张成交价。
    public static func update(sale: Sale, costs: SaleFees, prices: [String: String],
                              title: String = "这笔交易") throws -> TradeRequest {
        if let issue = issues(sale: sale, costs: costs, prices: prices).first { throw issue }
        guard let id = sale.id else { throw TradeIssue(.sale, "找不到销售单") }
        let body = Body(id: id, fees: costs.fees, postage: costs.postage, packing: costs.packing,
                        prices: sale.canEditPrices ? prices : nil)
        return try tradeRequest("/api/sale-update", body, "修改费用 · \(title)")
    }

    static func issues(sale: Sale, costs: SaleFees, prices: [String: String]) -> [TradeIssue] {
        guard sale.id?.isEmpty == false, sale.allowedActions.contains(.editCosts) else {
            return [TradeIssue(.sale, "只有售出中或已确认收货的销售单能修改费用")]
        }
        let currency = sale.currency ?? .cny
        let ids = (sale.items ?? []).compactMap(\.recordId)
        var result: [TradeIssue] = []
        if sale.canEditPrices {
            if !Set(prices.keys).isSubset(of: Set(ids)) || ids.count != sale.items?.count {
                result.append(TradeIssue(.selection, "请为每张专辑填写成交价"))
            }
            result += ids.compactMap {
                TradeRules.amountIssue(prices[$0] ?? "", field: .price($0), label: "成交价", currency: currency)
            }
        }
        return result + costs.issues(currency: currency)
    }

    private struct Body: Encodable {
        let id: String
        let fees: String
        let postage: String
        let packing: String
        let prices: [String: String]?
    }
}

/// 修改费用的可观察草稿，币种沿用销售单。
@MainActor @Observable
public final class SaleCostsModel {
    /// 服务器上的销售单。
    public let sale: Sale
    /// 以原售出币种填写的费用。
    public var costs: SaleFees
    /// 原币成交价，在允许改价的合单上可编辑。
    public private(set) var prices: [String: String]
    private let initialCosts: SaleFees
    private let initialPrices: [String: String]
    private let title: String

    /// 按销售单原币金额回填。标题用于待同步队列摘要。
    public init(sale: Sale, title: String = "这笔交易") {
        self.sale = sale
        self.title = title
        let jpy = sale.currency == .jpy
        initialCosts = SaleFees(fees: Self.shown(jpy ? sale.feesOriginal : sale.fees, jpy: jpy),
                                postage: Self.shown(jpy ? sale.postageOriginal : sale.postage, jpy: jpy),
                                packing: Self.shown(jpy ? sale.packingOriginal : sale.packing, jpy: jpy))
        initialPrices = Dictionary((sale.items ?? []).compactMap { item in
            item.recordId.map { ($0, Self.shown(jpy ? item.grossOriginal : item.gross, jpy: jpy)) }
        }, uniquingKeysWith: { first, _ in first })
        costs = initialCosts
        prices = initialPrices
    }

    /// 锁定为订单的售出币种，旧订单没有币种时按人民币。
    public var currency: Currency { sale.currency ?? .cny }
    /// 只有未由闲鱼同步的合单可以改价。
    public var canEditPrices: Bool { sale.canEditPrices }
    /// 私人渠道仅在旧单已有扣费时显示该字段。
    public var showsPlatformFee: Bool {
        !TradeRules.isPrivate(sale.channel) || (TradeRules.decimal(costs.fees) ?? 0) != 0
    }
    /// 保存前的字段问题。
    public var issues: [TradeIssue] { SaleCostsPayload.issues(sale: sale, costs: costs, prices: prices) }

    /// 编辑一张允许改价的副本。日元输入为整数。
    public func setPrice(_ value: String, for recordID: String) {
        guard canEditPrices, prices[recordID] != nil else { return }
        prices[recordID] = TradeRules.editedAmount(value, integer: currency == .jpy, zeroOnEmpty: false)
    }

    /// 编辑整单费用，清空即零。
    public func setFee(_ value: String, for field: SaleFees.Field) {
        costs[field] = TradeRules.editedAmount(value, integer: currency == .jpy)
    }

    /// 在线修改日元单且记账时未冻结报价，才查询原售出日。
    public func quoteDate(isOnline: Bool) -> String? {
        guard isOnline, currency == .jpy, sale.json["rateQuote"]?.objectMembers == nil,
              let date = sale.date, TradeRules.dateValue(date) != nil else { return nil }
        let changed = prices.contains { TradeRules.decimal($0.value) != initialPrices[$0.key].flatMap(TradeRules.decimal) }
            || SaleFees.Field.allCases.contains { TradeRules.decimal(costs[$0]) != TradeRules.decimal(initialCosts[$0]) }
        return changed ? date : nil
    }

    /// 在线估算变更，未修改的金额直接沿用服务器已入账人民币值。
    public func preview(in snapshot: LedgerSnapshot, isOnline: Bool, quote: TradeRateQuote? = nil) -> SalePreview? {
        TradePreviews.update(sale: sale, costs: costs, originalCosts: initialCosts,
                             prices: prices, originalPrices: initialPrices,
                             snapshot: snapshot, isOnline: isOnline, quote: quote)
    }

    /// 返回可直接入队的请求。
    public func save() throws -> TradeRequest {
        try SaleCostsPayload.update(sale: sale, costs: costs, prices: prices, title: title)
    }

    private static func shown(_ amount: Money?, jpy: Bool) -> String {
        guard let value = amount?.original else { return "0" }
        return jpy ? TradeRules.integerText(value) : value
    }
}
