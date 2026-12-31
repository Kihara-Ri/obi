// 委托文案、状态与定金摘要，对照 web/src/pages/ReservationCard.tsx 和 web/src/forms/{ReservationForms,ReserveStatus}.tsx。
import Foundation
import ObiCore

public enum ReservePresentation {
    public static func personConfirmation(_ person: ReservePerson) -> String {
        "删除客户「\(person.name)」？\(person.orders.count) 次委托、\(person.items.count) 张专辑的记录一并删除，已入库的专辑不受影响。"
    }

    public static func orderConfirmation(_ order: ReserveOrder) -> String {
        "删除这次委托？其中 \(order.items.count) 张专辑的记录一并删除，已入库的专辑不受影响。"
    }

    public static func itemConfirmation(_ target: ReserveTarget) -> String {
        target.isMine ? "从想要清单里删除这张？" : "删除这条预定？"
    }

    public static func unlinkLabel(_ target: ReserveTarget) -> String {
        target.item.recordID == nil ? "还没找到" : "不是这张"
    }

    public static func pendingIntakeTitle(_ target: ReserveTarget) -> String? {
        guard target.item.status == .found, target.item.recordID == nil else { return nil }
        return target.foundLabel + "，还没入库"
    }

    public static func rowTitle(_ item: ReserveItem) -> String {
        item.title.isEmpty ? item.artist : item.title
    }

    public static func rowDetail(_ item: ReserveItem, grouped: Bool) -> String {
        let via = item.via.map { "经 " + ($0.hasPrefix("MCP · ") ? String($0.dropFirst(6)) : $0) }
        return [grouped || item.title.isEmpty ? nil : item.artist, item.year,
                item.requirement, item.note, via].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "　")
    }

    /// 价格和定金单独给出，列表里比年份、备注醒目。填过价格的写「价 · 定金」；留空按全款，只写定金。
    public static func rowDeposit(_ item: ReserveItem) -> String? {
        let amounts = [item.price.map { "价 " + ReserveMoneyText.short($0.decimal) },
                       item.deposit.map { "定金 " + $0.formatted(as: .cny) }].compactMap { $0 }
        return amounts.isEmpty ? nil : amounts.joined(separator: "　")
    }

    /// 行尾只读状态的短标签，完整说法见 status。
    public static func stateTag(_ target: ReserveTarget, record: Record?) -> String {
        target.item.status == .found && record?.status == .transit ? "在途" : status(target, record: nil)
    }

    public static func status(_ target: ReserveTarget, record: Record?) -> String {
        switch target.item.status {
        case .wanted: target.isMine ? "想要" : "待找"
        case .found: target.foundLabel + (record?.status == .transit ? "　在途" : "")
        case .delivered: "已交付"
        }
    }

    public static func validDeposit(_ value: String) -> Bool {
        value.trimmed.isEmpty || value.trimmed.wholeMatch(of: /[0-9]+(\.[0-9]{0,2})?|\.[0-9]{1,2}/) != nil
    }

    public static func orderDetail(_ order: ReserveOrder) -> String {
        [order.due.isEmpty ? "" : "约定 " + LedgerDate.day(order.due), order.note]
            .filter { !$0.isEmpty }.joined(separator: "　")
    }

    /// 定金先说还剩多少。一张都没填定金时为空。与网页 ReservationCard 同一句。
    public static func orderMoney(_ order: ReserveOrder) -> String {
        let deposits = ReserveDeposits(order)
        guard deposits.hasAmount else { return "" }
        let total = deposits.perCopy + deposits.legacy
        return [deposits.used > 0 ? "定金剩 " + yuan(total - deposits.used) + " / 共 " + yuan(total) : "定金 " + yuan(total),
                deposits.legacy > 0 ? "含整次定金 " + yuan(deposits.legacy) : "",
                deposits.unset > 0 ? "\(deposits.unset) 张未定定金" : ""]
            .filter { !$0.isEmpty }.joined(separator: "　")
    }

    static func yuan(_ value: Decimal) -> String {
        "¥" + value.formatted(.number.locale(Locale(identifier: "zh_CN")).precision(.fractionLength(2)))
    }
}

public struct ReserveDeposits: Equatable, Sendable {
    public let perCopy: Decimal
    public let legacy: Decimal
    public let used: Decimal
    public let unset: Int
    public var hasAmount: Bool { perCopy + legacy > 0 }

    public init(_ order: ReserveOrder) {
        legacy = order.legacyDeposit?.decimal ?? 0
        perCopy = order.items.compactMap(\.deposit?.decimal).reduce(0, +)
        used = (order.depositSaleID == nil ? 0 : legacy)
            + order.items.filter(\.isLocked).compactMap(\.deposit?.decimal).reduce(0, +)
        unset = order.items.count { !$0.isLocked && $0.deposit == nil }
    }
}

public struct ReserveDelivery: Equatable, Sendable {
    public let personID: String
    public let name: String
    public let recordIDs: [String]
    public let deposit: Decimal
    /// 价格已定的几张（填了价格，或定金即全款），不再问价。没填价格且委托还有旧版整次定金的照常填。
    public let prices: [String: String]
    /// 其中还要收尾款的几张。
    public let due: [String: String]

    /// only 限定只交付其中几张（从库存勾选时），不给就是全部能交付的。
    public init?(_ person: ReservePerson, records: [Record], only: Set<String>? = nil) {
        let stocked = Set(records.filter { [.domestic, .overseas].contains($0.status) }.compactMap(\.id))
            .filter { only?.contains($0) ?? true }
        var ids: [String] = []
        var credit: Decimal = 0
        var prices: [String: String] = [:]
        var due: [String: String] = [:]
        for order in person.orders {
            let items = order.items.filter { $0.status == .found && $0.recordID.map(stocked.contains) == true }
            guard !items.isEmpty else { continue }
            ids += items.compactMap(\.recordID)
            credit += items.compactMap(\.deposit?.decimal).reduce(0, +)
            let whole = order.depositSaleID == nil ? order.legacyDeposit?.decimal ?? 0 : 0
            credit += whole
            for item in items {
                guard let id = item.recordID else { continue }
                if let price = item.price {
                    prices[id] = price.original
                    let rest = price.decimal - (item.deposit?.decimal ?? 0)
                    if rest > 0 { due[id] = NSDecimalNumber(decimal: rest).stringValue }
                } else if whole == 0, let paid = item.deposit, paid.decimal > 0 {
                    prices[id] = paid.original
                }
            }
        }
        guard !ids.isEmpty else { return nil }
        personID = person.id
        name = person.name
        recordIDs = ids
        deposit = credit
        self.prices = prices
        self.due = due
    }

    public func line(gross: Decimal?) -> String {
        guard deposit > 0 else { return "渠道「私人」，交付后这些专辑在预定里记为已交付。" }
        let paid = "已收定金 " + ReservePresentation.yuan(deposit)
        guard let gross else { return paid + "，填好成交价后算出还需收多少" }
        return gross <= deposit ? paid + "，不用再收款" : paid + "，还需收 " + ReservePresentation.yuan(gross - deposit)
    }
}
