// 销售单的收款与发货进度：等尾款 → 待发货 → 已发出。对照 web/src/core/sale-progress.ts 与 domain_sale_progress.py。
// 没有这些字段的旧单一律算已发出、款项已清。
import Foundation
import ObiCore

/// 售出中的三个阶段，决定卡片徽标和主按钮。
public enum SaleStage: Equatable, Sendable {
    /// 收了定金，尾款未到。
    case balance
    /// 款项已清，还没寄出。
    case ship
    /// 已寄出，等买家收货。
    case sent
}

extension Sale {
    /// 已收的人民币定金，已包含在成交额中。委托交付以委托为准。
    public var deposit: Money? { Money(json: json["deposit"]) ?? Money(json: json["reservation"]?["deposit"]) }
    /// 约定付尾款的日期。
    public var due: String? { json["due"]?.stringValue.nonEmpty }
    /// 收到尾款的日期。
    public var balancePaid: String? { json["balancePaid"]?.stringValue.nonEmpty }
    /// 还没寄出。
    public var awaitingShip: Bool { json["awaitingShip"]?.boolValue == true }
    /// 实际寄出的日期。
    public var shippedDate: String? { json["shippedDate"]?.stringValue.nonEmpty }
    /// 与别的交易一起寄出。
    public var isMerged: Bool { json["shipGroup"]?.stringValue.nonEmpty != nil }
    /// 归属客户，等着和这位客户的其他专辑一起寄。
    public var buyer: SaleDelivery? { Self.person(json["buyer"]) }
    /// 归属客户或委托人。
    public var customer: SaleDelivery? { buyer ?? Self.person(json["reservation"]) }

    /// 还没收到的尾款，没有定金或已收清为零。
    public var owed: Decimal {
        guard let deposit = deposit?.decimal, deposit != 0, balancePaid == nil, let gross = gross?.decimal else { return 0 }
        return TradeRules.rounded(max(0, gross - deposit), scale: 2)
    }

    /// 当前阶段。
    public var stage: SaleStage { !awaitingShip ? .sent : owed > 0 ? .balance : .ship }

    /// 钱已到账的交易，收货后只退了一部分款的也算。
    public var isSettled: Bool { status == "complete" || status == "refunded" && receivedDate.nonEmpty != nil }

    private static func person(_ json: JSONValue?) -> SaleDelivery? {
        guard let id = json?["personId"]?.stringValue.nonEmpty else { return nil }
        return SaleDelivery(personID: id, name: json?["name"]?.stringValue ?? "")
    }
}

/// 收款与发货的表单输入，记录售出和「定金与发货」共用。
public struct SaleProgressDraft: Equatable, Sendable {
    /// 还没寄出。
    public var awaitingShip = false
    /// 寄出日期，只在修改已有交易时填写。
    public var shippedDate = ""
    /// 已收定金，可留空。
    public var deposit = ""
    /// 约定付尾款的日期，可留空。
    public var due = ""
    /// 收到尾款的日期，未收为空。
    public var balancePaid = ""
    /// 归属客户 ID。
    public var buyer = ""

    /// 新交易默认已经寄出。
    public init() {}

    /// 回填已有交易。旧单没有寄出日期，先按售出日显示。
    public init(_ sale: Sale) {
        awaitingShip = sale.awaitingShip
        shippedDate = sale.shippedDate ?? (sale.awaitingShip ? "" : sale.date ?? "")
        deposit = sale.json["deposit"]?.stringValue ?? ""
        due = sale.due ?? ""
        balancePaid = sale.balancePaid ?? ""
        buyer = sale.buyer?.personID ?? ""
    }

    /// 填了非零定金。
    public var hasDeposit: Bool { (TradeRules.decimal(deposit) ?? 0) > 0 }

    func depositIssue(gross: Decimal?) -> TradeIssue? {
        if let issue = TradeRules.amountIssue(deposit, field: .deposit, label: "定金", optional: true) { return issue }
        guard let gross, let value = TradeRules.decimal(deposit), value > gross else { return nil }
        return TradeIssue(.deposit, "定金不能超过成交价")
    }
}

/// 合并发出的候选与运费分摊。
public enum SaleShipping {
    /// 同一位客户其余还没寄出的交易。
    public static func mates(of personID: String?, except saleID: String? = nil, in snapshot: LedgerSnapshot) -> [Sale] {
        guard let personID else { return [] }
        return snapshot.sales.map(Sale.init).filter {
            $0.status == "shipping" && $0.awaitingShip && $0.id != saleID && $0.customer?.personID == personID
        }
    }

    /// 默认勾上款项已清的。还差尾款的由用户决定要不要先寄。
    public static func defaults(_ mates: [Sale]) -> Set<String> { Set(mates.filter { $0.owed == 0 }.compactMap(\.id)) }

    /// 整包运费（含各单已填的）按张数平摊后，这一单的份额。
    static func share(_ postage: String, count: Int, mates: [Sale]) -> String {
        guard !mates.isEmpty, let own = TradeRules.decimal(postage) else { return postage }
        let total = mates.reduce(own) { $0 + ($1.postage?.decimal ?? 0) }
        let all = mates.reduce(count) { $0 + ($1.items?.count ?? 0) }
        return NSDecimalNumber(decimal: TradeRules.rounded(total * Decimal(count) / Decimal(all), scale: 2)).stringValue
    }
}
