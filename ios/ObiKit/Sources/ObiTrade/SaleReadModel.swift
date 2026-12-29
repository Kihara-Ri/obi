// 展示销售状态、明细、卡片费用及同步事实，对照 web/src/pages/SaleCard.tsx 与 server/trading_agent.py。
import Foundation
import ObiCore

extension Sale {
    /// 明确记录了闲鱼订单事实时，成交价以订单为准。
    public var isAgentOrder: Bool {
        guard let order = json["xianyuOrder"] else { return false }
        switch order {
        case .null, .bool(false), .string(""): return false
        case .number(let value): return Decimal(string: value) != 0
        default: return true
        }
    }

    /// 未从闲鱼同步且有多张副本的销售单才可以改价。
    public var canEditPrices: Bool { (items?.count ?? 0) > 1 && !isAgentOrder }

    /// 与网页销售单卡片一致的操作入口。
    public var allowedActions: [SaleAction] {
        switch status {
        case "shipping": [.editCosts, stage == .balance ? .payBalance : stage == .ship ? .ship : .receive,
                          .terms, .refund, .cancel]
        case "complete": [.refund, .editCosts]
        case "refunded": [.undoRefund]
        case "returned": [.undoRefund, .returnPostage]
        default: []
        }
    }
}

/// 购买记录和服务器销售明细的关联，保留副本身份及历史金额。
public struct SaleDetail: Equatable, Sendable {
    /// 用于打开副本详情的 ID。
    public var recordID: String? { item.recordId }
    /// 关联的实物副本，缺失时为 nil。
    public let record: Record?
    /// 服务端的成交价、分摊、到手及利润。
    public let item: SaleItem
}

/// 外部 Agent 写入的闲鱼订单或结算事实，直接从状态快照读取。
public struct SaleAgentFacts: Equatable, Sendable {
    /// 服务器保存了 Agent 的已付款订单凭据。
    public let hasPaidOrder: Bool
    /// 平台订单号。
    public let orderID: String?
    /// 已付款商品号。
    public let itemID: String?
    /// Agent 登记的付款日期。
    public let paidDate: String?
    /// Agent 已核实买家收货，nil 表示没有结算事实。
    public let buyerReceived: Bool?
    /// Agent 已核实的到账日期，可先于收货事实回报。
    public let settledDate: String?
    /// 双方事实齐全且服务器已按到账日期完成交易。
    public let isAgentSettled: Bool

    /// 只有含订单或结算事实的销售单才生成标记。
    public init?(_ sale: Sale) {
        let settlement = sale.json["xianyuSettlement"]
        guard sale.isAgentOrder || settlement?.objectMembers != nil else { return nil }
        let order = sale.json["xianyuOrder"]
        hasPaidOrder = sale.isAgentOrder
        orderID = sale.orderId.nonEmpty ?? order?["orderId"]?.stringValue
        itemID = order?["itemId"]?.stringValue
        paidDate = order?["date"]?.stringValue
        buyerReceived = settlement?["buyerReceived"]?.boolValue
        settledDate = settlement?["settledDate"]?.stringValue.nonEmpty
        isAgentSettled = buyerReceived == true && settledDate != nil
            && sale.status == "complete" && sale.receivedDate == settledDate
    }
}

/// 一项网页销售单费用行，折算及原币值均来自服务器。
public struct SaleCharge: Equatable, Sendable {
    /// 如「成交」「扣费」或「寄回运费」。
    public let label: String
    /// 人民币显示金额。
    public let cny: Decimal?
    /// 日元订单的原币显示金额。
    public let yen: Money?
}

/// 一张用于售出中、交易记录或确认收货摘要的销售单卡片。
public struct SaleCardModel: Equatable, Sendable {
    /// 网页的逾期待收货阈值，必须严格超过七天。
    public static let longWaitDays = 7
    /// 服务器销售单。
    public let sale: Sale
    /// 逐张明细，顺序与销售单 items 一致。
    public let details: [SaleDetail]
    /// 是否展示买入成本与利润。
    public let showsProfit: Bool
    /// 售出中才有待收货天数。
    public let waitDays: Int?
    /// 约定的尾款日已到。
    var dueArrived = false
    var today = "" // 列表按哪天算，决定尾款日带不带年份；空值按系统日期。
    /// 需要提醒：寄出超过七天，或尾款日已到。
    public var isOverdue: Bool {
        sale.stage == .balance ? dueArrived : sale.stage == .sent && (waitDays ?? 0) > Self.longWaitDays
    }
    /// 卡片徽标的网页文案。
    public var badge: String? {
        if let waitDays {
            switch sale.stage {
            case .balance: return "等尾款" + (sale.due.map { " · " + LedgerDate.day($0, today: today) } ?? "")
            case .ship: return sale.buyer == nil ? "待发货" : "待合并发货"
            case .sent: return "已 \(waitDays) 天"
            }
        }
        return sale.unshipped == true ? "未发货退款" : sale.status.flatMap(saleStatusLabel)
    }
    /// 久等时提示催收货，尾款日到了提示联系买家。
    public var overdueHint: String? {
        guard isOverdue else { return nil }
        return sale.stage == .balance ? "约定的尾款日到了，可以联系买家" : "等待较久，可以催买家确认收货"
    }
    /// 平台图标辅助阅读文案。
    public var channelLabel: String? { sale.channel.nonEmpty.map { "平台 \($0)" } }
    /// 售出日期、非售出中的到账日期、订单号和地址，按卡片顺序。
    public var info: [String] {
        [sale.date.nonEmpty.map { "\(LedgerDate.day($0))售出" },
         sale.shippedDate.flatMap { $0 == sale.date ? nil : "\(LedgerDate.day($0))\(sale.isMerged ? "合并发出" : "发出")" },
         sale.buyer.map { "给 \($0.name)" },
         waitDays == nil ? sale.receivedDate.nonEmpty.map { "\(LedgerDate.day($0))到账" } : nil,
         sale.orderId.nonEmpty.map { "单 \($0)" }, sale.address.nonEmpty].compactMap { $0 }
    }
    /// 合单张数及备注，可直接用于卡片副行。
    public var countAndNote: String? {
        let count = sale.items?.count ?? 0
        return [count > 1 ? "\(count) 张" : nil, sale.note.nonEmpty].compactMap { $0 }.joined(separator: " · ").nonEmptyValue
    }
    /// 卡片可用操作。
    public var actions: [SaleAction] { sale.allowedActions }
    /// 外部同步标记与结算事实。
    public var agent: SaleAgentFacts? { SaleAgentFacts(sale) }
    /// 售出中使用「预计到手」，历史使用「到手」。
    public var netLabel: String { waitDays == nil ? "到手" : "预计到手" }
    /// 售出中的预计利润与历史利润文案。
    public var profitLabel: String { waitDays == nil ? "利润" : "预估利润" }
    /// 已有逐张到手金额的整单合计。
    public var net: Decimal? { sum((sale.items ?? []).map { $0.net?.decimal }) }
    /// 任一张利润缺失时，卡片整单利润显示待补。
    public var profit: Decimal? { showsProfit ? sum((sale.items ?? []).map { $0.profit?.decimal }) : nil }
    /// 售出中可展示成本已知的小计。完整利润仍使用服务器逐张利润的总和。
    public var knownShippingProfit: Decimal? {
        guard waitDays != nil, showsProfit else { return nil }
        let known = details.compactMap { $0.item.profit?.decimal }
        return known.isEmpty ? nil : known.reduce(0, +)
    }
    /// 网页的合单利润「待补」提示。
    public var hasUnknownProfits: Bool { showsProfit && (sale.items ?? []).contains { $0.profit == nil } }
    /// 已退货单的寄回运费操作文案。
    public var returnPostageTitle: String? {
        sale.status == "returned" ? (sale.returnPostage == nil ? "填寄回运费" : "修改寄回运费") : nil
    }
    /// 售出中收过定金、仍需支付的成交额。尾款已收为 nil。
    public var remainingAfterDeposit: Decimal? {
        guard waitDays != nil, let deposit = sale.deposit?.decimal, deposit != 0, sale.balancePaid == nil else { return nil }
        return sale.owed
    }
    /// 成交、扣费、运费、打包、退款和寄回运费，零值费用按网页规则隐藏。
    public var charges: [SaleCharge] {
        func charge(_ label: String, _ cny: Money?, _ yen: Money? = nil) -> SaleCharge {
            SaleCharge(label: label, cny: cny?.decimal, yen: sale.currency == .jpy ? yen : nil)
        }
        var rows = [charge("成交", sale.gross, sale.grossOriginal)]
        for row in [charge("扣费", sale.fees, sale.feesOriginal), charge("运费", sale.postage, sale.postageOriginal),
                    charge("打包", sale.packing, sale.packingOriginal)] where row.cny != nil && row.cny != 0 {
            rows.append(row)
        }
        if sale.status == "refunded" || sale.status == "returned" {
            let refund = sum((sale.items ?? []).map { $0.refund?.decimal })
            rows.append(SaleCharge(label: "退款", cny: refund, yen: nil))
        }
        if let returnPostage = sale.returnPostage { rows.append(charge("寄回运费", returnPostage)) }
        return rows
    }
}

func saleStatusLabel(_ status: String) -> String? {
    switch status {
    case "shipping": "售出中"
    case "complete": "已售出"
    case "cancelled": "已撤销"
    case "refunded": "已退款"
    case "returned": "已退货"
    default: nil
    }
}

extension Optional where Wrapped == String {
    var nonEmpty: String? { flatMap(\.nonEmptyValue) }
}

extension String {
    var nonEmptyValue: String? { isEmpty ? nil : self }
}
