// 连接库存批量条与移库、移除、打包和上架操作，对照 web/src/pages/BulkBar.tsx 与 forms/shared.ts。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

@MainActor @Observable
final class InventoryFlowActions {
    var selection = InventorySelection()
    var bulkActions: [InventoryBulkAction]?
    var destination: ShelfGroup?
    var openSwipe: String?
    var sale: StockSale?
    var sheet: InventoryFlowSheet?
    var receipt: InventoryMoveReceipt?
    @ObservationIgnored var showPending: () -> Void = {}
    let submission = FlowSubmission()

    func run(_ action: InventoryBulkAction, ledger: LedgerModel, onQueue: () -> Void) async {
        guard action.disabledReason == nil else { return }
        switch action.kind {
        case .ship: sheet = .ship(action.ids)
        case .joinShipment: sheet = .join(action.ids)
        case .list: sheet = .listing(action.ids)
        case .toOverseas: await move(to: .overseas, ids: action.ids, ledger: ledger, onQueue: onQueue)
        case .moveToTrash:
            if await submission.send({ try FlowPayload.moveToTrash(ids: action.ids) }, to: ledger) { onQueue() }
        case .unlist:
            if await submission.send({ try FlowPayload.unlist(ids: action.ids) }, to: ledger) { onQueue() }
        case .sell, .deliver: sale = StockSale(ids: action.ids, model: ledger, fromBulkBar: true)
        }
    }

    func move(to destination: InventoryShelf, ids: [String], ledger: LedgerModel, onQueue: () -> Void = {}) async {
        let move = InventoryMoveReceipt(destination: destination, ids: ids, snapshot: ledger.snapshot)
        let success = await submission.send({
            if destination == .domestic, let id = ids.first { return try FlowPayload.toDomestic(id: id) }
            return try FlowPayload.toOverseas(ids: ids)
        }, to: ledger)
        if success {
            receipt = move
            onQueue()
        }
    }

    func undo(_ receipt: InventoryMoveReceipt, ledger: LedgerModel) async {
        guard receipt.allowsUndo(in: ledger.snapshot) else { return }
        if await submission.send(receipt.undo, to: ledger) { self.receipt = nil }
    }
}

enum InventoryFlowSheet: Identifiable {
    case ship([String]), join([String]), listing([String])

    var id: String {
        switch self {
        case .ship: "ship"
        case .join: "join"
        case .listing: "listing"
        }
    }

    var requiresCirculation: Bool {
        switch self {
        case .ship, .join: true
        case .listing: false
        }
    }

    @MainActor @ViewBuilder func content(ledger: LedgerModel, onQueue: @escaping () -> Void) -> some View {
        switch self {
        case .ship(let ids): ShipFormView(ledger: ledger, ids: ids, onQueue: onQueue)
        case .join(let ids): JoinShipmentView(ledger: ledger, ids: ids, onQueue: onQueue)
        case .listing(let ids): BulkListingView(ledger: ledger, ids: ids, onQueue: onQueue)
        }
    }
}

struct InventoryUndoRow: View {
    let ledger: LedgerModel
    let flow: InventoryFlowActions

    var body: some View {
        let receipt = availableReceipt
        if let receipt {
            VStack(alignment: .leading) {
                Label(receipt.success, systemImage: "checkmark.circle")
                Button("撤销") { Task { await flow.undo(receipt, ledger: ledger) } }
                    .buttonStyle(.borderless)
                    .disabled(flow.submission.busy)
            }
            .entryTransition()
            .sensoryFeedback(.success, trigger: receipt)
        }
    }

    private var availableReceipt: InventoryMoveReceipt? {
        guard LedgerModules(modules: ledger.tables.modules).circulation,
              let receipt = flow.receipt,
              FlowQueuePresentation.operations(ledger.pending, paths: ["/api/bulk"], id: receipt.ids.first,
                                               action: receipt.action).isEmpty,
              receipt.allowsUndo(in: ledger.snapshot) else { return nil }
        return receipt
    }
}
