// 「定金与发货」和「发货」两张表单的输入与请求，对照 web/src/forms/SaleProgressForm.tsx。
import Foundation
import ObiCore
import Observation

/// 修改已有交易的定金、尾款日、发货状态和归属客户。
@MainActor @Observable
public final class SaleTermsModel {
    /// 修改前的销售单。
    public let sale: Sale
    /// 当前输入。
    public var draft: SaleProgressDraft
    private let initial: SaleProgressDraft
    private let title: String

    /// 从销售单回填。
    public init(sale: Sale, title: String) {
        self.sale = sale
        self.title = title
        initial = SaleProgressDraft(sale)
        draft = initial
    }

    /// 委托交付的定金和客户以委托为准。
    public var isFixed: Bool { sale.json["reservation"]?.objectMembers != nil }
    /// 日元交易不记定金。
    public var takesDeposit: Bool { sale.currency != .jpy }
    /// 有未保存的改动。
    public var edited: Bool { draft != initial }
    /// 保存前的字段问题。
    public var issues: [TradeIssue] {
        SaleActionPayload.issues(sale, action: .terms)
            + [isFixed ? nil : draft.depositIssue(gross: sale.gross?.decimal),
               draft.awaitingShip ? nil : TradeRules.dateIssue(draft.shippedDate, "发货日期"),
               draft.due.isEmpty ? nil : TradeRules.dateIssue(draft.due, "尾款日")].compactMap { $0 }
    }

    /// 返回可直接入队的请求。
    public func save() throws -> TradeRequest {
        if let issue = issues.first { throw issue }
        // 旧单没有寄出日期：没改动就不替它补一个。
        let keepsShipping = !sale.awaitingShip && sale.shippedDate == nil && draft.shippedDate == initial.shippedDate
        let body = Body(id: sale.id ?? "", action: SaleAction.terms.rawValue, awaitingShip: draft.awaitingShip,
                        shippedDate: draft.awaitingShip || keepsShipping ? nil : draft.shippedDate, due: draft.due,
                        balancePaid: draft.balancePaid, deposit: isFixed ? nil : draft.deposit,
                        buyer: isFixed ? nil : draft.buyer)
        return try tradeRequest("/api/sale-action", body, "定金与发货 · \(title)")
    }

    private struct Body: Encodable {
        let id: String
        let action: String
        let awaitingShip: Bool
        let shippedDate: String?
        let due: String
        let balancePaid: String
        let deposit: String?
        let buyer: String?
    }
}

/// 寄出一笔交易，可带上同一位客户的其他待发交易。
@MainActor @Observable
public final class SaleShipModel {
    /// 主交易。
    public let sale: Sale
    /// 可以一起寄的交易。
    public let mates: [Sale]
    /// 勾选的交易 ID。
    public var chosen: Set<String>
    /// 寄出日期。
    public var date: String
    private var typed: String?
    private let title: String
    private let initial: (chosen: Set<String>, date: String)

    /// 候选取自同步账本，默认勾上款项已清的。
    public init(sale: Sale, snapshot: LedgerSnapshot, title: String, today: String = TradeRules.today()) {
        self.sale = sale
        self.title = title
        mates = SaleShipping.mates(of: sale.customer?.personID, except: sale.id, in: snapshot)
        chosen = SaleShipping.defaults(mates)
        date = today
        initial = (SaleShipping.defaults(mates), today)
    }

    /// 这次一起寄出的全部交易。
    public var together: [Sale] { [sale] + mates.filter { $0.id.map(chosen.contains) == true } }
    /// 日元交易的运费在「修改费用」里填。
    public var takesPostage: Bool { together.allSatisfy { $0.currency != .jpy } }
    /// 整包运费。没改过就跟着勾选的交易合计。
    public var postage: String {
        get {
            typed ?? NSDecimalNumber(decimal: together.compactMap { $0.postage?.decimal }.reduce(0, +)).stringValue
        }
        set { typed = TradeRules.editedAmount(newValue) }
    }
    /// 有未保存的改动。
    public var edited: Bool { typed != nil || chosen != initial.chosen || date != initial.date }
    /// 保存前的字段问题。
    public var issues: [TradeIssue] {
        together.flatMap { SaleActionPayload.issues($0, action: .ship) }
            + [TradeRules.dateIssue(date, "发货日期"), takesPostage && typed != nil
               ? TradeRules.amountIssue(postage, field: .fee(.postage), label: "寄出运费") : nil].compactMap { $0 }
    }

    /// 返回可直接入队的请求。
    public func save() throws -> TradeRequest {
        if let issue = issues.first { throw issue }
        let body = Body(ids: together.compactMap(\.id), action: SaleAction.ship.rawValue, date: date,
                        postage: takesPostage ? typed : nil)
        return try tradeRequest("/api/sale-action", body,
                                together.count > 1 ? "一起发出 \(together.count) 笔" : "发货 · \(title)")
    }

    private struct Body: Encodable {
        let ids: [String]
        let action: String
        let date: String
        let postage: String?
    }
}
