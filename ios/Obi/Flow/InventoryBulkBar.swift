// 原生库存批量条，对照 web/src/pages/BulkBar.tsx。
import ObiFlow
import SwiftUI
import ObiSync

struct InventoryBulkBar: View {
    let actions: [InventoryBulkAction]
    let flow: InventoryFlowActions
    let ledger: LedgerModel

    var body: some View {
        let plan = InventoryActionPlan(actions)
        let empty = actions.allSatisfy { $0.ids.isEmpty }
        HStack(spacing: 6) {
            if let ids = plan.saleIDs {
                BundleSaleButton(recordIDs: ids) { flow.selection.exit() }
                    .buttonStyle(BulkButtonStyle(primary: true))
                    .entryTransition()
            }
            ForEach(plan.inline, id: \.kind) { action in
                button(action).buttonStyle(BulkButtonStyle(primary: action.primary)).entryTransition()
            }
            if !plan.more.isEmpty {
                Menu {
                    ForEach(plan.more, id: \.kind) { action in button(action) }
                } label: {
                    Text("更多").frame(maxWidth: .infinity, minHeight: 46).contentShape(Capsule())
                }
                .buttonStyle(.plain).disabled(empty).entryTransition()
            }
        }
        .font(.system(size: 14, weight: .medium)).foregroundStyle(ObiInk.text)
        .padding(6).obiDockSurface()
        .disabled(flow.submission.busy || !flow.selection.isSelecting)
        .ledgerAnimation(value: actions)
    }

    private func button(_ action: InventoryBulkAction) -> some View {
        Button(action.label, role: action.kind == .moveToTrash ? .destructive : nil) {
            guard flow.bulkActions?.contains(action) == true else { return }
            Task { await flow.run(action, ledger: ledger) { flow.selection.exit() } }
        }
        .contentTransition(.opacity)
        .disabled(action.disabledReason != nil)
    }
}

private struct BulkButtonStyle: ButtonStyle {
    let primary: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, minHeight: 46)
            .foregroundStyle(primary ? ObiInk.black : ObiInk.text)
            .background(primary ? ObiInk.yellow : .clear, in: Capsule())
            .contentShape(Capsule())
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
            .ledgerAnimation(value: enabled)
    }
}
