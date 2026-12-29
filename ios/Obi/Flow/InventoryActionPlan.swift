// 批量条可见动作与「更多」顺序，对照 web/src/pages/BulkBar.tsx。
import ObiFlow

struct InventoryActionPlan {
    let inline: [InventoryBulkAction]
    let more: [InventoryBulkAction]

    init(_ actions: [InventoryBulkAction]) {
        let count = actions.count > 3 ? 2 : actions.count
        inline = Array(actions.prefix(count))
        more = Array(actions.dropFirst(count))
    }
}
