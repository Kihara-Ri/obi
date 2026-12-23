// 原生库存批量条与可复用勾选行，对照 web/src/pages/BulkBar.tsx、ShelfPage.tsx。
import ObiFlow
import SwiftUI
import ObiSync

struct FlowSelectionRow<Content: View>: View {
    let selected: Bool
    var inventory = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let toggle: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: inventory ? .center : .top, spacing: inventory ? WebMetric.rowGap : nil) {
                if inventory {
                    Circle().fill(selected ? ObiInk.yellow : ObiInk.track)
                        .overlay { Circle().strokeBorder(selected ? ObiInk.yellow : ObiInk.strongLine, lineWidth: 2) }
                        .frame(width: WebMetric.checkSide, height: WebMetric.checkSide)
                        .overlay {
                            Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                                .foregroundStyle(ObiInk.black).opacity(selected ? 1 : 0)
                                .scaleEffect(reduceMotion || selected ? 1 : 0.4)
                        }
                        .frame(width: WebMetric.checkLead).accessibilityHidden(true)
                } else {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle").obiType(.body)
                        .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                        .accessibilityHidden(true)
                }
                content()
                if !inventory { Spacer(minLength: 0) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(selected ? "已选择" : "未选择")
        .ledgerAnimation(value: selected)
    }
}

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
