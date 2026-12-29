// 定义销售单动作与确认请求，对照 web/src/{pages/SaleCard,forms/ConfirmForm}.tsx 与 storage.py 的 sale_action。
import Foundation
import ObiCore

/// 网页各销售状态提供的操作。
public enum SaleAction: String, Equatable, Sendable {
    /// 编辑共享费用，允许时也改合单逐张价格。
    case editCosts
    /// 登记收到尾款。
    case payBalance = "pay_balance"
    /// 登记寄出，可与同一位客户的其他交易合并。
    case ship
    /// 修改定金、尾款日、发货状态和归属客户。
    case terms
    /// 确认收货和到账。
    case receive
    /// 撤销售出。
    case cancel
    /// 办理退款或退货。
    case refund
    /// 撤销退款或退货。
    case undoRefund = "undo_refund"
    /// 补填或修改寄回运费。
    case returnPostage = "return_postage"

    /// 确认表单和操作入口的网页文案。
    public var title: String {
        switch self {
        case .editCosts: "修改费用"
        case .payBalance: "收到尾款"
        case .ship: "发货"
        case .terms: "定金与发货"
        case .receive: "确认收货"
        case .cancel: "撤销售出"
        case .refund: "退款 / 退货"
        case .undoRefund: "撤销退款"
        case .returnPostage: "寄回运费"
        }
    }
}

/// 办理退款的场景。收货前是没发货退款或退货，收货后是退货或只退款。
public enum SaleRefundMode: String, CaseIterable, Sendable {
    /// 未发货的退款，副本回原库存。
    case unshipped
    /// 已发货后退回国内库存。
    case returned
    /// 收货后只退款，专辑留给买家。
    case kept

    /// 这笔交易现在能选的场景。
    public static func choices(for sale: Sale) -> [SaleRefundMode] {
        sale.status == "complete" ? [.returned, .kept] : [.unshipped, .returned]
    }

    /// 退款场景选项文案。
    public func title(for sale: Sale) -> String {
        switch self {
        case .unshipped: "还没发货 · 退款"
        case .returned: sale.status == "complete" ? "退货 · 专辑寄回" : "已发货 · 退货"
        case .kept: "仅退款 · 买家留着"
        }
    }
}

/// 逐项生成网页销售确认动作请求。
public enum SaleActionPayload {
    /// 确认买家收货，登记到账日。
    public static func receive(_ sale: Sale, date: String, title: String) throws -> TradeRequest {
        try make(sale, action: .receive, date: date, summary: "确认到账 · \(title)")
    }

    /// 登记收到尾款的日期。
    public static func payBalance(_ sale: Sale, date: String, title: String) throws -> TradeRequest {
        try make(sale, action: .payBalance, date: date, summary: "收到尾款 · \(title)")
    }

    /// 撤销售出，沿用网页附带的日期字段。
    public static func cancel(_ sale: Sale, date: String, title: String) throws -> TradeRequest {
        try make(sale, action: .cancel, date: date, summary: "撤销售出 · \(title)")
    }

    /// 未发货退款，用人民币金额，省略寄回运费字段。
    public static func refundUnshipped(_ sale: Sale, refund: String, date: String, title: String) throws -> TradeRequest {
        try make(sale, action: .refund, date: date, mode: .unshipped, refund: refund,
                 summary: "确认退款 · \(title)")
    }

    /// 已发货退货，退款和可留空的寄回运费均为人民币。
    public static func returnShipped(_ sale: Sale, refund: String, returnPostage: String = "",
                                     date: String, title: String) throws -> TradeRequest {
        try make(sale, action: .refund, date: date, mode: .returned, refund: refund, postage: returnPostage,
                 summary: "确认退货 · \(title)")
    }

    /// 收货后只退款，专辑留给买家。
    public static func refundKept(_ sale: Sale, refund: String, date: String, title: String) throws -> TradeRequest {
        try make(sale, action: .refund, date: date, mode: .kept, refund: refund, summary: "确认退款 · \(title)")
    }

    /// 撤销退款或退货，附上网页同样发送的日期。
    public static func undoRefund(_ sale: Sale, date: String, title: String) throws -> TradeRequest {
        try make(sale, action: .undoRefund, date: date, summary: "撤销退款 · \(title)")
    }

    /// 补填、修改或清掉退货寄回运费，留空由服务器清除。
    public static func returnPostage(_ sale: Sale, postage: String, title: String) throws -> TradeRequest {
        try make(sale, action: .returnPostage, postage: postage, summary: "寄回运费 · \(title)")
    }

    static func issues(_ sale: Sale, action: SaleAction, date: String = "", mode: SaleRefundMode? = nil,
                       refund: String = "", postage: String = "") -> [TradeIssue] {
        guard sale.id?.isEmpty == false, sale.allowedActions.contains(action), action != .editCosts else {
            let message: String
            switch action {
            case .editCosts: message = "只有售出中或已确认收货的销售单能修改费用"
            case .undoRefund: message = "只有已退款或已退货的交易能撤销退款"
            case .returnPostage: message = "只有已退货的交易能填寄回运费"
            default: message = sale.status == "complete" ? "已确认收货，只能修改销售费用或登记退款、退货"
                : "这笔交易已处理，不能重复操作"
            }
            return [TradeIssue(.sale, message)]
        }
        var result: [TradeIssue] = []
        if action == .refund {
            if mode == nil { result.append(TradeIssue(.refundMode, "请先选择退款场景")) }
            if let issue = TradeRules.amountIssue(refund, field: .refund, label: "退款总额", maximum: sale.gross) {
                result.append(issue)
            }
        }
        if action == .returnPostage || action == .refund && mode == .returned {
            if let issue = TradeRules.amountIssue(postage, field: .returnPostage, label: "寄回运费", optional: true) {
                result.append(issue)
            }
        }
        if [.receive, .refund, .payBalance].contains(action) {
            let label = action == .receive ? "到账日期" : action == .refund ? "退款日期" : "收款日期"
            if let issue = TradeRules.dateIssue(date, label) {
                result.append(issue)
            } else if action == .refund, sale.status == "complete", date < (sale.receivedDate.nonEmpty ?? sale.date ?? "") {
                result.append(TradeIssue(.date, "退款日期不能早于到账日期"))
            }
        }
        return result
    }

    private static func make(_ sale: Sale, action: SaleAction, date: String? = nil,
                             mode: SaleRefundMode? = nil, refund: String? = nil, postage: String? = nil,
                             summary: String) throws -> TradeRequest {
        if let issue = issues(sale, action: action, date: date ?? "", mode: mode,
                              refund: refund ?? "", postage: postage ?? "").first { throw issue }
        guard let id = sale.id else { throw TradeIssue(.sale, "找不到销售单") }
        let body = Body(id: id, action: action.rawValue, date: date, refund: refund,
                        unshipped: mode.map { $0 == .unshipped }, returned: mode.map { $0 == .returned },
                        returnPostage: postage)
        return try tradeRequest("/api/sale-action", body, summary)
    }

    private struct Body: Encodable {
        let id: String
        let action: String
        let date: String?
        let refund: String?
        let unshipped: Bool?
        let returned: Bool?
        let returnPostage: String?
    }
}
