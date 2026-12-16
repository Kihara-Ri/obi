// 批量条可见动作与「更多」顺序，对照 web/src/pages/BulkBar.tsx。
import ObiFlow

struct InventoryActionPlan {
    let inline: [InventoryBulkAction]
    let more: [InventoryBulkAction]
    let saleIDs: [String]?
    var hasTradeSlot: Bool { saleIDs != nil }

    init(_ actions: [InventoryBulkAction]) {
        saleIDs = actions.first { $0.kind == .sell }?.ids
        let flow = actions.filter { $0.kind != .sell }
        let visible = actions.count > 3 ? 2 : actions.count
        let count = visible - (saleIDs == nil ? 0 : 1)
        inline = Array(flow.prefix(count))
        more = Array(flow.dropFirst(count))
    }
}
