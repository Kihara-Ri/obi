// 原生库存批量条与可复用勾选行，对照 web/src/pages/BulkBar.tsx、ShelfPage.tsx。
import ObiFlow
import SwiftUI

struct FlowSelectionRow<Content: View>: View {
    let selected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let toggle: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .top) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                    .accessibilityHidden(true)
                content()
                Spacer(minLength: 0)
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

struct InventoryBulkBar<Extra: View>: View {
    let ids: [String]
    let actions: [InventoryBulkAction]
    let run: (InventoryBulkAction) -> Void
    @ViewBuilder let extra: (Set<String>) -> Extra

    private var plan: InventoryActionPlan { InventoryActionPlan(actions) }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                count
                Spacer()
                controls
            }
            VStack(alignment: .leading) {
                count
                controls
            }
        }
        .padding()
        .glassEffect(in: .rect(cornerRadius: 24))
        .padding(.horizontal)
        .entryTransition()
        .ledgerAnimation(value: ids)
        .ledgerAnimation(value: actions)
    }

    private var count: some View {
        Text("已选 \(ids.count) 张")
            .font(.subheadline.monospacedDigit())
            .contentTransition(.numericText())
            .fixedSize(horizontal: true, vertical: false)
    }

    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack { buttons }
            VStack(alignment: .leading) { buttons }
        }
    }

    @ViewBuilder private var buttons: some View {
        if plan.hasTradeSlot { extra(Set(ids)).disabled(ids.isEmpty) }
        ForEach(plan.inline, id: \.kind) { action in
            if action.primary {
                actionButton(action).buttonStyle(.borderedProminent).fixedSize()
            } else {
                actionButton(action).buttonStyle(.bordered).fixedSize()
            }
        }
        if !plan.more.isEmpty {
            Menu("更多") {
                ForEach(plan.more, id: \.kind) { action in actionButton(action) }
            }
            .disabled(ids.isEmpty)
        }
    }

    private func actionButton(_ action: InventoryBulkAction) -> some View {
        Button(action.label, role: action.kind == .moveToTrash ? .destructive : nil) { run(action) }
            .disabled(action.disabledReason != nil)
    }
}

extension InventoryBulkBar where Extra == EmptyView {
    init(ids: [String], actions: [InventoryBulkAction], run: @escaping (InventoryBulkAction) -> Void) {
        self.init(ids: ids, actions: actions, run: run, extra: { _ in EmptyView() })
    }
}
