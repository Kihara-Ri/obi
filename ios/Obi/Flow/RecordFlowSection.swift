// 管理页的库存位置切换与移除，对照 web/src/forms/detail/FlowSection.tsx。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct RecordFlowContext {
    let ledger: LedgerModel
    let covers: CoverLoader?
}

private extension EnvironmentValues {
    @Entry var recordFlowContext: RecordFlowContext? = nil
}

extension View {
    func flowContext(_ ledger: LedgerModel, covers: CoverLoader?) -> some View {
        environment(\.recordFlowContext, RecordFlowContext(ledger: ledger, covers: covers))
    }
}

struct RecordFlowSection: View {
    let record: Record

    @Environment(\.recordFlowContext) private var context
    @State private var flow = InventoryFlowActions()

    var body: some View {
        if let context {
            let ledger = context.ledger
            let modules = LedgerModules(modules: ledger.tables.modules)
            let available = InventoryRecordFlow(record: record, circulation: modules.circulation)
            let queue = record.id.map {
                FlowQueuePresentation.operations(ledger.pending, paths: ["/api/bulk"], id: $0)
            } ?? []
            let blocked = flow.submission.busy || queue.contains { $0.state == .waiting }
            ObiSection("流转", icon: .web(.box)) {
                if let id = record.id, let destination = available.moveDestination {
                    ObiSegments(values: [InventoryShelf.overseas, .domestic], selection: Binding(
                        get: { destination == .domestic ? .overseas : .domestic },
                        set: { value in
                            guard value == destination else { return }
                            Task { await flow.move(to: value, ids: [id], ledger: ledger) }
                        }
                    ), enabled: { _ in !blocked }) { Text($0 == .overseas ? "海外库存" : "国内库存") }
                        .accessibilityElement(children: .contain).accessibilityLabel("当前位置")
                        .entryTransition()
                } else {
                    ObiFieldRows(fields: [("当前位置", InventoryRecordFlow.position(record.status,
                                                                             circulation: modules.circulation))])
                        .entryTransition()
                }
                if let hint = InventoryRecordFlow.hint(record.status, circulation: modules.circulation,
                                                       trading: modules.trading) {
                    ObiNote(text: hint).entryTransition()
                }
                VStack(alignment: .leading, spacing: 8) {
                    FlowQueueStatus(ledger: ledger, operations: queue)
                    InventoryUndoRow(ledger: ledger, flow: flow)
                }.padding(.top, 8)
                if let id = record.id, available.canMoveToTrash {
                    Button("移除", role: .destructive) {
                        Task { _ = await flow.submission.send({ try FlowPayload.moveToTrash(ids: [id]) }, to: ledger) }
                    }
                    .buttonStyle(DrawerButton()).padding(.top, 6)
                    .entryTransition()
                    .disabled(blocked)
                }
            }
            .flowFeedback(flow.submission)
            .ledgerAnimation(value: queue)
            .ledgerAnimation(value: ledger.tables.audit)
            .ledgerAnimation(value: available)
            .ledgerAnimation(value: modules)
        }
    }
}
