// 库存行和详情共用上架表单入口及取消上架写入，对照 web/src/{pages/ShelfPage.tsx,forms/DetailDrawer.tsx}。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

enum ListingFormRoute: Identifiable {
    case list(String)
    case edit(Record)

    var id: String {
        switch self {
        case .list(let id): "list:\(id)"
        case .edit(let record): "edit:\(record.id ?? "")"
        }
    }

    @MainActor @ViewBuilder func content(ledger: LedgerModel) -> some View {
        NavigationStack {
            switch self {
            case .list(let id): BulkListingView(ledger: ledger, ids: [id], onQueue: {})
            case .edit(let record):
                if let id = record.id {
                    BulkListingView(ledger: ledger, ids: [id], editing: record, onQueue: {})
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

@MainActor @Observable
final class ListingActions {
    var form: ListingFormRoute?
    let submission = FlowSubmission()

    func run(_ action: ListingDetails.Action, id: String, ledger: LedgerModel) {
        switch action {
        case .list: form = .list(id)
        case .unlist:
            Task { _ = await submission.send({ try FlowPayload.unlist(ids: [id]) }, to: ledger) }
        }
    }
}

struct ListingActionButton: View {
    let action: ListingDetails.Action
    let record: Record
    let ledger: LedgerModel
    let actions: ListingActions
    var swipeFlow: InventoryFlowActions?

    var body: some View {
        if let id = record.id {
            let waiting = ListingPresentation.operations(ledger.pending, id: id)
            Button(swipeFlow == nil ? ListingPresentation.label(action) : (action == .list ? "上架" : "下架"),
                   systemImage: action == .list ? "tag" : "tag.slash") {
                swipeFlow?.openSwipe = nil
                actions.run(action, id: id, ledger: ledger)
            }
            .accessibilityLabel(ListingPresentation.accessibilityLabel(
                action, title: record.title?.whenFilled ?? "未命名专辑"))
            .disabled(ListingPresentation.blocksAction(waiting, busy: actions.submission.busy))
        }
    }
}
