// 原生签收与回滚确认及受阻跳转，对照 web/src/forms/ConfirmForm.tsx、RollbackBlockers.tsx 和 pages/SaleDrawer.tsx。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct ShipmentConfirmationView: View {
    let action: ShipmentConfirmation
    let shipmentID: String
    let ledger: LedgerModel
    let covers: CoverLoader?
    var rejection: String? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var day = FlowDay.today()
    @State private var submission = FlowSubmission()

    var body: some View {
        let shipment = ShipmentReadModel(snapshot: ledger.snapshot).shipment(id: shipmentID)
        let blockers = RollbackBlockers(shipmentID: shipmentID, snapshot: ledger.snapshot, serverMessage: rejection)
        let blocked = action == .undoArrival && (!blockers.entries.isEmpty || rejection != nil)
        let allowed = shipment?.status == (action == .arrive ? "transit" : "arrived")
        ObiForm {
            if blocked {
                RollbackBlockersRows(blockers: blockers, ledger: ledger, covers: covers)
                    .entryTransition()
            } else if let shipment, allowed {
                Section {
                    Text(action.message(count: ShipmentPresentation(shipment).count)).entryTransition()
                    if action == .arrive {
                        FlowDateField(title: "签收日期", text: $day)
                        Text("误操作可在「最近签收」里回滚。").obiType(.control).foregroundStyle(.secondary)
                    }
                }
                .entryTransition()
            } else {
                ContentUnavailableView("包裹状态已变更", image: WebIcon.box.rawValue).entryTransition()
            }
        }
        .navigationTitle(blocked ? "还不能回滚签收" : action.title)
        .navigationBarTitleDisplayMode(.inline)
        .copyDetails(model: ledger, covers: covers)
        .ledgerAnimation(value: blockers)
        .ledgerAnimation(value: shipment)
        .toolbar {
            if blocked {
                ToolbarItem(placement: .confirmationAction) { Button("知道了") { dismiss() } }
            } else {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(submission.busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认") { send() }.disabled(!allowed || submission.busy)
                }
            }
        }
        .flowFeedback(submission)
    }

    private func send() {
        Task {
            if await submission.send({ try action.request(shipmentID: shipmentID, date: day) }, to: ledger) { dismiss() }
        }
    }
}

private struct RollbackBlockersRows: View {
    let blockers: RollbackBlockers
    let ledger: LedgerModel
    let covers: CoverLoader?

    var body: some View {
        let modules = LedgerModules(ledger.snapshot)
        if let message = blockers.serverMessage {
            Text(message).entryTransition()
        }
        if !blockers.entries.isEmpty {
            Section {
                ForEach(blockers.visibleEntries, id: \.record.id) { blocker in
                    switch blocker.destination {
                    case .sale(let id):
                        NavigationLink {
                            RollbackSaleView(id: id, ledger: ledger, covers: covers)
                        } label: {
                            row(blocker, modules: modules)
                        }
                        .accessibilityHint("查看售出单")
                    case .record(let id):
                        NavigationLink(value: CopyLink(id)) { row(blocker, modules: modules) }
                            .accessibilityHint("查看专辑详情")
                    }
                }
                if blockers.hasMore { Text("等 \(blockers.entries.count) 张").entryTransition() }
            } header: {
                Text("这批 \(blockers.total) 张里有 \(blockers.entries.count) 张不在国内库存").obiSectionTitle()
                    .contentTransition(.numericText())
            } footer: {
                ForEach(blockers.fixes, id: \.self) { Text($0).entryTransition() }
            }
        }
    }

    private func row(_ blocker: RollbackBlocker, modules: LedgerModules) -> some View {
        CopyRow(record: blocker.record, covers: covers, lastSynced: ledger.lastSynced,
                amount: InventoryRecordFlow.position(blocker.record.status, circulation: modules.circulation),
                amountLabel: "状态")
            .entryTransition()
    }
}
