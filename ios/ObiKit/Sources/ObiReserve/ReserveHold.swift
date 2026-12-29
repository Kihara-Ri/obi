// 已找到、尚未交付的副本归哪位客户、定金收了没有，对照 web/src/core/reservations.ts 的 reservedBy。
import ObiCore

/// 副本上「已预定」标签的内容。
public struct ReserveHold: Equatable, Sendable {
    /// 客户称呼。
    public let name: String
    /// 这张记了定金，或所在委托还有没抵扣的旧版整次定金。
    public let paid: Bool

    /// 标签文案。
    public var title: String { "已预定 · \(name)" }
    /// 定金状态文案。
    public var depositTitle: String { paid ? "定金已结" : "定金未结" }
}

extension ReserveLedger {
    /// 这些副本全是同一位客户的预定时按交付登记，对照 web/src/core/reservations.ts 的 deliveryFor。
    public func delivery(for ids: [String], records: [Record]) -> ReserveDelivery? {
        let wanted = Set(ids)
        return people.lazy.compactMap { ReserveDelivery($0, records: records, only: wanted) }
            .first { Set($0.recordIDs) == wanted }
    }

    /// 按副本 ID 查预定，自己想要的不算。
    public var holds: [String: ReserveHold] {
        var result: [String: ReserveHold] = [:]
        for person in people {
            for order in person.orders {
                let whole = order.depositSaleID == nil && (order.legacyDeposit?.decimal ?? 0) > 0
                for item in order.items where item.status == .found {
                    guard let id = item.recordID, !id.isEmpty else { continue }
                    result[id] = ReserveHold(name: person.name, paid: (item.deposit?.decimal ?? 0) > 0 || whole)
                }
            }
        }
        return result
    }
}
