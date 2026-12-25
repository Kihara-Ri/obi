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

    @State private var day = FlowDay.today()

    var body: some View {
        let shipment = ShipmentReadModel(snapshot: ledger.snapshot).shipment(id: shipmentID)
        let blockers = RollbackBlockers(shipmentID: shipmentID, snapshot: ledger.snapshot, serverMessage: rejection)
        let blocked = action == .undoArrival && (!blockers.entries.isEmpty || rejection != nil)
        let allowed = shipment?.status == (action == .arrive ? "transit" : "arrived")
        FlowPanel(title: blocked ? "还不能回滚签收" : action.title, submitTitle: blocked ? nil : "确认",
                  closeTitle: blocked ? "知道了" : "取消", canSubmit: allowed, ledger: ledger,
                  request: { try action.request(shipmentID: shipmentID, date: day) }) {
            if blocked {
                RollbackBlockersRows(blockers: blockers, ledger: ledger, covers: covers).entryTransition()
            } else if let shipment, allowed {
                Section {
                    if action == .arrive { ObiDateChips(title: "签收日期", day: $day) }
                } header: {
                    Text(action.message(count: ShipmentPresentation(shipment).count))
                        .obiType(.body).foregroundStyle(ObiInk.text).fixedSize(horizontal: false, vertical: true)
                        .obiFormMargin(bottom: 12)
                } footer: {
                    if action == .arrive { ShipmentNote("误操作可在「最近签收」里回滚。").obiFormMargin(top: 10) }
                }
                .entryTransition()
            } else {
                ContentUnavailableView("包裹状态已变更", image: WebIcon.box.rawValue).entryTransition()
            }
        }
        .copyDetails(model: ledger, covers: covers)
        .obiEditPanel(height: blocked ? 0.62 : action == .arrive ? 0.42 : 0.32)
        .ledgerAnimation(value: blockers)
        .ledgerAnimation(value: shipment)
    }
}

private struct RollbackBlockersRows: View {
    let blockers: RollbackBlockers
    let ledger: LedgerModel
    let covers: CoverLoader?

    var body: some View {
        let modules = LedgerModules(modules: ledger.tables.modules)
        if let message = blockers.serverMessage {
            Section {} header: {
                Text(message).obiType(.control).foregroundStyle(ObiInk.text).obiFormMargin(bottom: 8)
            }
            .entryTransition()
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
                Text("这批 \(blockers.total) 张里有 \(blockers.entries.count) 张不在国内库存")
                    .obiType(.control).foregroundStyle(ObiInk.muted).contentTransition(.numericText()).obiFormMargin(bottom: 8)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(blockers.fixes, id: \.self) { ShipmentNote($0).entryTransition() }
                }
                .obiFormMargin(top: 10)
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
