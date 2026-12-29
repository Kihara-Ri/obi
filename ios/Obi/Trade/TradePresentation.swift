// 交易与确认表单的纯展示文案，对照 web/src/{pages/SaleCard,forms/ConfirmForm,forms/SaleForm}.tsx。
import Foundation
import ObiCore
import ObiTrade

enum TradePresentation {
    static let searchPrompt = "搜索专辑、艺人或地址…"
    static let offlineRate = "联网后由服务器折算"

    static func title(_ record: Record?) -> String { record?.title?.whenFilled ?? "未命名专辑" }

    /// 售出表单专辑名下方的一行：艺人、版本标签、成本。
    static func albumLine(_ record: Record?, showsCost: Bool) -> String {
        var parts = [record?.artist?.whenFilled].compactMap { $0 } + (record.map { ShelfLabels($0).tags } ?? [])
        if showsCost { parts.append(record?.cost.map { "成本 \($0.formatted(as: .cny))" } ?? "成本待补") }
        return parts.joined(separator: " · ")
    }

    static func saleTitle(_ card: SaleCardModel) -> String {
        let first = card.details.first?.record?.title?.whenFilled ?? "这笔交易"
        return card.details.count > 1 ? "\(first) 等 \(card.details.count) 张" : first
    }

    static func amount(_ value: Decimal?, currency: Currency = .cny) -> String {
        value.map { formatAmount($0, currency: currency) } ?? "—"
    }

    static func originalAmount(yen: Money?, cny: Decimal?) -> String {
        if let yen { return "\(yen.formatted(as: .jpy))（\(amount(cny))）" }
        return amount(cny)
    }

    static func rateLine(online: Bool, hasPrice: Bool, quoteRequested: Bool,
                         quote: TradeRateQuote?, gross: Decimal?) -> String {
        if !online { return offlineRate }
        if !hasPrice { return "—" }
        if !quoteRequested { return gross.map { "折合 \(amount($0))" } ?? "—" }
        let label = quote?.label ?? "暂无可靠汇率"
        if let gross, quote?.rate != nil { return "折合 \(amount(gross)) · \(label)" }
        return label
    }

    static func actionTitle(_ action: SaleAction, card: SaleCardModel) -> String {
        action == .returnPostage ? card.returnPostageTitle ?? action.title : action.title
    }

    static func agentLabel(_ facts: SaleAgentFacts) -> String {
        facts.isAgentSettled ? "闲鱼同步 · 已结算" : "闲鱼同步"
    }

    static func visibleActions(_ card: SaleCardModel, hasPendingWrite: Bool) -> [SaleAction] {
        card.sale.id?.isEmpty == false && !hasPendingWrite ? card.actions : []
    }

    static func bundleProfit(_ card: SaleCardModel) -> (title: String, value: String) {
        if card.hasUnknownProfits, let profit = card.knownShippingProfit {
            return ("预估利润（成本已知）", amount(profit))
        }
        return (card.profitLabel, card.hasUnknownProfits ? "待补" : amount(card.profit))
    }

    static func showsShippingAmounts(_ summary: ShippingSummary, hasQueuedSales: Bool) -> Bool {
        if summary.orderCount == 0 { return !hasQueuedSales }
        return summary.amountOrderCount > 0
    }

    static func refundNote(_ mode: SaleRefundMode?, sale: Sale, modules: LedgerModules) -> String {
        let received = sale.status == "complete"
        let scene = switch mode {
        case .unshipped:
            "专辑没离手，回到售出前的库存；平台扣费与寄出运费清零，不计损失。"
        case .returned:
            "买家收到后退回，专辑回到\(modules.circulation ? "国内库存" : "我的收藏")；平台扣费、寄出运费与自己承担的寄回运费记为损失。"
        case .kept:
            "专辑仍算已售出，退掉的钱从到手和利润里扣。"
        case nil:
            received ? "先选场景：专辑寄回来，还是只退一部分钱。" : "先选场景：还没发货就退款，还是买家收到后退货。"
        }
        guard received, mode != nil else { return scene }
        let day = sale.receivedDate?.whenFilled.map { LedgerDate.day($0) } ?? ""
        return scene + "\(day)到账时已经算进去的\(modules.acquisition ? "利润" : "到手")，在处理日期那个月减掉。"
    }

    static func confirmationNote(_ action: SaleAction, sale: Sale, acquisition: Bool) -> String {
        switch action {
        case .receive:
            "交易将转为「已售出」，\(acquisition ? "利润" : "到账金额")计入统计；平台扣费与寄出运费仍可修改。"
        case .cancel:
            "用于纠正误记或未成交，专辑回到原状态，交易保留撤销历史。"
        case .undoRefund:
            "用于纠正点错的退款 / 退货：交易回到「\(sale.receivedDate?.whenFilled == nil ? "售出中" : "已售出")」，退款金额清空"
            + (sale.status == "returned" || sale.unshipped == true
               ? "，退回库存的专辑重新挂回这笔交易（专辑已再次售出或移动时不能撤销）" : "")
            + (sale.unshipped == true ? "，清零的平台扣费与寄出运费恢复" : "")
            + (sale.returnPostage != nil ? "，寄回运费清空" : "")
            + "。之后可重新选退款或退货。"
        case .returnPostage:
            "买家退回专辑时由你承担的运费，与寄出运费分开记，计入这笔交易的损失；买家承担就留空。"
        case .refund, .editCosts, .payBalance, .ship, .terms:
            ""
        }
    }

    static func issueMessage(_ issue: TradeIssue) -> String {
        let field: String
        switch issue.field {
        case .price: field = "成交价"
        case .fee(let fee): field = feeTitle(fee)
        case .refund: field = "退款总额"
        case .deposit: field = "已收定金"
        case .returnPostage: field = "寄回运费"
        default: return issue.message
        }
        return "\(field) · \(issue.message)"
    }

    static func feeTitle(_ field: SaleFees.Field) -> String {
        switch field {
        case .fees: "平台扣费合计"
        case .postage: "寄出运费"
        case .packing: "打包费"
        }
    }

    /// 确认收货摘要里写全称，售出卡片上用短的。
    static func chargeTitle(_ label: String) -> String {
        ["成交": "成交价", "扣费": "平台扣费", "运费": "寄出运费", "打包": "打包费"][label] ?? label
    }

    static func formTitle(bundle: Bool) -> String { bundle ? "合单售出" : "记录售出" }

    static func stockName(circulation: Bool) -> String { circulation ? "国内库存" : "我的收藏" }
}
