// 批量条可见动作与「更多」顺序，对照 web/src/pages/BulkBar.tsx。
import ObiFlow

struct InventoryActionPlan {
    let inline: [InventoryBulkAction]
    let more: [InventoryBulkAction]
    let hasTradeSlot: Bool

    init(_ actions: [InventoryBulkAction]) {
        hasTradeSlot = actions.contains { $0.kind == .sell }
        let flow = actions.filter { $0.kind != .sell }
        let visible = actions.count > 3 ? 2 : actions.count
        let count = visible - (hasTradeSlot ? 1 : 0)
        inline = Array(flow.prefix(count))
        more = Array(flow.dropFirst(count))
    }
}
