// 保存记录售出与费用表单的输入，对照 web/src/forms/{SaleForm,SalePrices,SaleCostsForm}.tsx。
import Foundation
import ObiCore

/// 平台扣费、寄出运费与打包费均以整单原币输入。
public struct SaleFees: Codable, Equatable, Sendable {
    /// 表单中的费用字段。
    public enum Field: String, CaseIterable, Sendable {
        /// 平台扣费。
        case fees
        /// 寄出运费。
        case postage
        /// 打包费。
        case packing

        var label: String {
            switch self {
            case .fees: "平台扣费"
            case .postage: "寄出运费"
            case .packing: "打包费"
            }
        }
    }

    /// 平台扣费合计。
    public var fees: String
    /// 寄出运费。
    public var postage: String
    /// 打包费。
    public var packing: String

    /// 新交易的费用默认是零。
    public init(fees: String = "0", postage: String = "0", packing: String = "0") {
        self.fees = fees
        self.postage = postage
        self.packing = packing
    }

    /// 通过字段名绑定共用的金额输入。
    public subscript(field: Field) -> String {
        get {
            switch field {
            case .fees: fees
            case .postage: postage
            case .packing: packing
            }
        }
        set {
            switch field {
            case .fees: fees = newValue
            case .postage: postage = newValue
            case .packing: packing = newValue
            }
        }
    }

    func issues(currency: Currency) -> [TradeIssue] {
        Field.allCases.compactMap {
            TradeRules.amountIssue(self[$0], field: .fee($0), label: $0.label, currency: currency)
        }
    }

    func map(_ transform: (String) -> String) -> Self {
        Self(fees: transform(fees), postage: transform(postage), packing: transform(packing))
    }
}

/// 预定交付打开同一卖出表单时带入的委托人。
public struct SaleDelivery: Equatable, Sendable {
    /// 委托人 ID。
    public let personID: String
    /// 买家称呼。
    public let name: String

    /// 创建预定交付上下文。
    public init(personID: String, name: String) {
        self.personID = personID
        self.name = name
    }
}

/// 记录售出表单的原币草稿，可直接用于请求生成器。
public struct SaleDraft: Equatable, Sendable {
    /// 每张副本的原币成交价。
    public var prices: [String: String]
    /// 售出日期。
    public var date: String
    /// 平台扣费、寄出运费与打包费。
    public var costs: SaleFees
    /// 售出渠道。
    public var channel: String
    /// 买家地址或私人渠道的买家称呼。
    public var address: String
    /// 平台订单号。
    public var orderID: String
    /// 销售备注。
    public var note: String
    /// 售出币种。
    public var currency: Currency
    /// 收款与发货进度，默认已经寄出。
    public var progress = SaleProgressDraft()
    /// 交付时一起寄出的已有交易，由表单模型写入。
    var shipWith: [String] = []
    /// 预定交付的委托人，普通卖出时省略。
    public let delivery: SaleDelivery?

    /// 创建记录售出草稿，日期默认今天。
    public init(prices: [String: String] = [:], date: String = TradeRules.today(), costs: SaleFees = .init(),
                channel: String = "闲鱼", address: String? = nil, orderID: String = "", note: String = "",
                currency: Currency = .cny, delivery: SaleDelivery? = nil) {
        self.prices = prices
        self.date = date
        self.costs = costs
        self.channel = delivery == nil ? channel : TradeRules.privateChannel
        self.address = address ?? delivery?.name ?? ""
        self.orderID = orderID
        self.note = note
        self.currency = currency
        self.delivery = delivery
    }

    /// 委托交付以委托里的定金为准，日元交易不记定金。
    public var takesDeposit: Bool { delivery == nil && currency == .cny }

    var effectiveChannel: String { delivery == nil ? channel : TradeRules.privateChannel }

    var effectiveCosts: SaleFees {
        var result = costs.map { $0.isEmpty ? "0" : $0 }
        if TradeRules.isPrivate(effectiveChannel) { result.fees = "0" }
        return result
    }

    /// 逐件原币成交合计，缺少任何一份价格时返回 nil。
    public func total(for ids: [String]) -> Decimal? {
        let amounts = ids.compactMap { prices[$0].flatMap(TradeRules.decimal) }
        guard !ids.isEmpty, amounts.count == ids.count else { return nil }
        return amounts.reduce(0, +)
    }

    /// 返回可定位到金额、日期或地址输入的校验问题。
    public func issues(for ids: [String]) -> [TradeIssue] {
        if ids.isEmpty || ids.contains("") { return [TradeIssue(.selection, "请选择要出售的专辑")] }
        if Set(ids).count != ids.count || !Set(prices.keys).isSubset(of: Set(ids)) {
            return [TradeIssue(.selection, "请为每张专辑填写成交价")]
        }
        var result = ids.compactMap {
            TradeRules.amountIssue(prices[$0] ?? "", field: .price($0), label: "成交价", currency: currency)
        }
        if let issue = TradeRules.dateIssue(date, "售出日期") { result.append(issue) }
        result += effectiveCosts.issues(currency: currency)
        if takesDeposit, let issue = progress.depositIssue(gross: total(for: ids)) { result.append(issue) }
        if address.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count > 500 {
            result.append(TradeIssue(.address, "地址过长"))
        }
        return result
    }
}
