// 副本详情中的运输关联与流转，对照 web/src/forms/detail/FlowSection.tsx、ManagePage.tsx 和 ShipmentDrawer.tsx。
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
            let modules = LedgerModules(ledger.snapshot)
            let shipment = ShipmentReadModel(snapshot: ledger.snapshot).shipment(for: record)
            let available = InventoryRecordFlow(record: record, circulation: modules.circulation)
            let queue = record.id.map {
                FlowQueuePresentation.operations(ledger.pending, paths: ["/api/bulk"], id: $0)
            } ?? []
            if let shipment, let id = shipment.id {
                let info = ShipmentPresentation(shipment)
                Section {
                    NavigationLink {
                        ShipmentDetailView(id: id, ledger: ledger, covers: context.covers)
                    } label: {
                        LabeledContent(info.entryTitle, value: info.entryDate ?? "—")
                            .contentTransition(.opacity)
                    }
                    .accessibilityHint("查看运输批次")
                }
                .entryTransition()
                .ledgerAnimation(value: shipment)
            }
            Section {
                if let id = record.id, let destination = available.moveDestination {
                    Picker("当前位置", selection: Binding(
                        get: { destination == .domestic ? InventoryShelf.overseas : .domestic },
                        set: { value in
                            guard value == destination else { return }
                            Task { await flow.move(to: value, ids: [id], ledger: ledger) }
                        }
                    )) {
                        Text("海外库存").tag(InventoryShelf.overseas)
                        Text("国内库存").tag(InventoryShelf.domestic)
                    }
                    .pickerStyle(.segmented)
                    .entryTransition()
                    .disabled(flow.submission.busy || queue.contains { $0.state == .waiting })
                } else {
                    LabeledContent("当前位置", value: InventoryRecordFlow.position(record.status,
                                                                                  circulation: modules.circulation))
                        .contentTransition(.opacity)
                        .entryTransition()
                }
                if let hint = InventoryRecordFlow.hint(record.status, circulation: modules.circulation,
                                                       trading: modules.trading) {
                    Text(hint).font(.footnote).foregroundStyle(.secondary)
                        .contentTransition(.opacity).entryTransition()
                }
                if let id = record.id, available.canMoveToTrash {
                    Button("移除", role: .destructive) {
                        Task { _ = await flow.submission.send({ try FlowPayload.moveToTrash(ids: [id]) }, to: ledger) }
                    }
                    .entryTransition()
                    .disabled(flow.submission.busy || queue.contains { $0.state == .waiting })
                }
                FlowQueueStatus(ledger: ledger, operations: queue)
                InventoryUndoRow(ledger: ledger, flow: flow)
            } header: { Text("流转") }
            .flowFeedback(flow.submission)
            .ledgerAnimation(value: queue)
            .ledgerAnimation(value: ledger.snapshot.audit)
            .ledgerAnimation(value: available)
            .ledgerAnimation(value: modules)
        }
    }
}
