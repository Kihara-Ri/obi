// 单张上架操作文案与队列状态，对照 web/src/{pages/ShelfPage.tsx,forms/DetailDrawer.tsx,forms/ListingForm.tsx}。
import ObiFlow
import ObiSync

struct ListingPresentation {
    static func title(count: Int, editing: Bool) -> String {
        if editing { return "编辑上架信息" }
        return count > 1 ? "批量上架" : "标记上架"
    }

    static func label(_ action: ListingDetails.Action) -> String {
        switch action {
        case .list: "上架"
        case .unlist: "取消上架"
        }
    }

    static func accessibilityLabel(_ action: ListingDetails.Action, title: String) -> String {
        "\(action == .list ? "标记上架" : "取消上架")：\(title)"
    }

    static func operations(_ queue: [PendingOperation], id: String? = nil) -> [PendingOperation] {
        FlowQueuePresentation.operations(queue, paths: ["/api/listing/details"], id: id)
            + FlowQueuePresentation.operations(queue, paths: ["/api/bulk"], id: id, action: "unlist")
    }

    static func blocksAction(_ operations: [PendingOperation], busy: Bool) -> Bool {
        busy || operations.contains { $0.state == .waiting }
    }
}
