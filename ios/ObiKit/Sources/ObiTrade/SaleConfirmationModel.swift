// 绑定确认收货、撤销和退款表单，对照 web/src/forms/ConfirmForm.tsx。
import Foundation
import ObiCore
import Observation

/// 确认表单中的可观察输入，服务端确认后才改变本地账本。
@MainActor @Observable
public final class SaleConfirmationModel {
    /// 当前确认的动作。
    public let action: SaleAction
    /// 确认前服务器已记录的销售单。
    public let sale: Sale
    /// 到账或退款处理日，默认今天。
    public var date: String
    /// 人民币退款额，默认整单成交额。
    public var refund: String
    /// 人民币寄回运费，可留空。
    public var returnPostage: String
    /// 退款或退货场景，打开时要求主动选择。
    public var mode: SaleRefundMode? {
        // 收货后只退款多半只退一部分，不替他填满。
        didSet { if sale.status == "complete", mode != oldValue { refund = mode == .kept ? "" : sale.gross?.original ?? "" } }
    }
    private let title: String

    /// 从销售单回填退款金额和寄回运费。
    public init(action: SaleAction, sale: Sale, title: String = "这笔交易", today: String = TradeRules.today()) {
        self.action = action
        self.sale = sale
        self.title = title
        date = today
        refund = sale.gross?.original ?? ""
        returnPostage = sale.returnPostage?.original ?? ""
    }

    /// 退货或补填寄回运费时显示该输入。
    public var showsReturnPostage: Bool { action == .returnPostage || (action == .refund && mode == .returned) }
    /// 保存前的字段问题。
    public var issues: [TradeIssue] {
        SaleActionPayload.issues(sale, action: action, date: date, mode: mode, refund: refund, postage: returnPostage)
    }

    /// 网页要求先明确选择退款场景，其他校验在提交时提示。
    public var canConfirm: Bool { action != .refund || mode != nil }

    /// 网页确认按钮文案。
    public var confirmationTitle: String {
        switch action {
        case .receive: "确认收货"
        case .payBalance: "收到尾款"
        case .refund: mode == .returned ? "确认退货" : "确认退款"
        case .returnPostage: "保存"
        default: "确认"
        }
    }

    /// 返回可直接入队的确认请求。
    public func save() throws -> TradeRequest {
        if let issue = issues.first { throw issue }
        switch action {
        case .receive: return try SaleActionPayload.receive(sale, date: date, title: title)
        case .cancel: return try SaleActionPayload.cancel(sale, date: date, title: title)
        case .refund:
            if mode == .returned {
                return try SaleActionPayload.returnShipped(sale, refund: refund, returnPostage: returnPostage,
                                                           date: date, title: title)
            }
            if mode == .kept { return try SaleActionPayload.refundKept(sale, refund: refund, date: date, title: title) }
            return try SaleActionPayload.refundUnshipped(sale, refund: refund, date: date, title: title)
        case .undoRefund: return try SaleActionPayload.undoRefund(sale, date: date, title: title)
        case .returnPostage: return try SaleActionPayload.returnPostage(sale, postage: returnPostage, title: title)
        case .payBalance: return try SaleActionPayload.payBalance(sale, date: date, title: title)
        case .editCosts, .ship, .terms: throw TradeIssue(.sale, "请打开对应的表单")
        }
    }
}
