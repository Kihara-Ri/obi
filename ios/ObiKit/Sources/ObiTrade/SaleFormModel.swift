// 绑定单张和合单卖出表单，对照 web/src/forms/{SaleForm,SalePrices}.tsx。
import Foundation
import ObiCore
import Observation

/// 一次记录售出的表单状态，保存时只生成可入队的请求。
@MainActor @Observable
public final class SaleFormModel {
    /// 所选副本按入口传入的顺序显示。
    public let records: [Record]
    /// 表单的原币金额、日期及渠道等输入。
    public var draft: SaleDraft
    /// 是否展开自定义渠道输入。
    public var showsCustomChannel = false
    private let snapshot: LedgerSnapshot
    private let savedChannel: String

    /// 带入所选副本、同步账本和调用者保存的上次渠道。
    public init(records: [Record], snapshot: LedgerSnapshot, lastChannel: String = "闲鱼",
                today: String = TradeRules.today(), delivery: SaleDelivery? = nil) {
        self.records = records
        self.snapshot = snapshot
        savedChannel = delivery == nil ? lastChannel : TradeRules.privateChannel
        draft = SaleDraft(date: today, channel: savedChannel,
                          currency: savedChannel == "メルカリ" ? .jpy : .cny, delivery: delivery)
    }

    /// 副本选择顺序，与网页 prices 的输入行一致。
    public var recordIDs: [String] { records.map { $0.id ?? "" } }
    /// 是否逐张定价。
    public var isBundle: Bool { records.count > 1 }
    /// 是否显示平台扣费输入。
    public var showsPlatformFee: Bool { !TradeRules.isPrivate(draft.effectiveChannel) }
    /// 历史渠道候选，保留当次输入和上次使用的值。
    public var channels: [String] {
        TradeRules.channels(in: snapshot, saved: savedChannel, current: draft.effectiveChannel)
    }
    /// 逐张价格填齐后显示原币合计。
    public var total: Decimal? { draft.total(for: recordIDs) }
    /// 保存前的字段问题。
    public var issues: [TradeIssue] { draft.issues(for: recordIDs) }

    /// 选择渠道块时按平台选择币种，沿用原输入金额。
    public func selectChannel(_ channel: String) {
        guard draft.delivery == nil else { return }
        draft.channel = channel
        draft.currency = channel == "メルカリ" ? .jpy : .cny
        showsCustomChannel = false
    }

    /// 自定义输入只在匹配日本平台时自动切换币种。
    public func setCustomChannel(_ channel: String) {
        guard draft.delivery == nil else { return }
        draft.channel = channel
        if channel.trimmingCharacters(in: .whitespacesAndNewlines) == "メルカリ" { draft.currency = .jpy }
    }

    /// 显式切换币种时，切到日元才取整。
    public func switchCurrency(to currency: Currency) {
        draft.currency = currency
        if currency == .jpy {
            draft.prices = draft.prices.mapValues(TradeRules.integerText)
            draft.costs = draft.costs.map(TradeRules.integerText)
        }
    }

    /// 编辑某张的价格。网页单张日元价允许小数，合单日元价格输入为整数。
    public func setPrice(_ value: String, for recordID: String) {
        guard recordIDs.contains(recordID) else { return }
        draft.prices[recordID] = TradeRules.editedAmount(value, integer: isBundle && draft.currency == .jpy,
                                                        zeroOnEmpty: false)
    }

    /// 编辑整单费用，清空即零。
    public func setFee(_ value: String, for field: SaleFees.Field) {
        draft.costs[field] = TradeRules.editedAmount(value, integer: draft.currency == .jpy)
    }

    /// 在线且有非零日元金额时才请求售出日汇率。
    public func quoteDate(isOnline: Bool) -> String? {
        guard isOnline, draft.currency == .jpy, TradeRules.dateValue(draft.date) != nil else { return nil }
        let costs = SaleFees.Field.allCases.map { draft.effectiveCosts[$0] }
        let amounts = Array(draft.prices.values) + costs
        return amounts.contains { (TradeRules.decimal($0) ?? 0) != 0 } ? draft.date : nil
    }

    /// 在线展示草稿估算，日期变化后忽略旧报价。
    public func preview(isOnline: Bool, quote: TradeRateQuote? = nil, showsProfit: Bool? = nil) -> SalePreview? {
        TradePreviews.creation(draft: draft, records: records, isOnline: isOnline, quote: quote,
                               showsProfit: showsProfit ?? snapshot.modules.map(Modules.init)?.acquisition ?? true)
    }

    /// 返回可直接入队的请求。界面可在保存时记录非委托渠道供下次回填。
    public func save() throws -> TradeRequest {
        if let issue = issues.first { throw issue }
        if isBundle { return try SalePayload.bundle(recordIDs: recordIDs, draft: draft) }
        return try SalePayload.single(recordID: recordIDs[0], title: records.first?.title ?? "这张专辑", draft: draft)
    }
}
