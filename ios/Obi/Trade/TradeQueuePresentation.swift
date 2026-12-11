// 从队列正文关联已排队的交易，遵守 D-066；页面对应 web/src/pages/{ShippingPage,TradesPage,SaleCard}.tsx。
import Foundation
import ObiSync
import ObiTrade

struct TradeQueuePresentation: Equatable {
    struct Entry: Identifiable, Equatable {
        let operation: PendingOperation
        let target: TradeRequestTarget

        var id: UUID { operation.id }
        var needsAttention: Bool { operation.state != .waiting }
        var label: String { needsAttention ? "待处理" : "已排队" }

        // 只比较身份和状态，队列金额既不进入界面也不驱动动画。
        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.id == rhs.id && lhs.operation.state == rhs.operation.state
        }
    }

    let entries: [Entry]

    init(_ operations: [PendingOperation]) {
        entries = operations.compactMap { operation in
            TradeRequestTarget(path: operation.path, body: operation.body).map {
                Entry(operation: operation, target: $0)
            }
        }
    }

    var newSales: [Entry] {
        entries.filter { if case .copies = $0.target { true } else { false } }
    }

    var saleIDs: Set<[UInt8]> {
        Set(entries.compactMap {
            guard case .sale(let id) = $0.target else { return nil }
            return Array(id.utf8)
        })
    }

    func entry(forSale id: String?) -> Entry? {
        guard let id else { return nil }
        return matching {
            guard case .sale(let sale) = $0 else { return false }
            return sale.utf8.elementsEqual(id.utf8)
        }
    }

    func entry(forCopy id: String?) -> Entry? {
        guard let id else { return nil }
        return matching {
            guard case .copies(let ids) = $0 else { return false }
            return ids.contains { $0.utf8.elementsEqual(id.utf8) }
        }
    }

    private func matching(_ matches: (TradeRequestTarget) -> Bool) -> Entry? {
        let matching = entries.filter { matches($0.target) }
        return matching.first(where: \.needsAttention) ?? matching.first
    }
}
