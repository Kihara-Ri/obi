// 包裹显示已入账金额及原生展开按钮，对照 web/src/pages/ShipmentCard.tsx 和 ShipmentStack.tsx。
import ObiFlow
import SwiftUI

struct ShipmentFacts: View {
    let info: ShipmentPresentation
    let status: String

    var body: some View {
        VStack(alignment: .leading) {
            Text(info.method).font(.headline)
            if let batch = info.batch { Text(batch).monospacedDigit().entryTransition() }
            Text(status).font(.subheadline.weight(.medium))
            if let shipped = info.shipped { Text("\(shipped) · \(info.count) 张").entryTransition() }
            Text("运费 \(info.freight)").monospacedDigit()
            if let packing = info.packing { Text("打包 \(packing)").monospacedDigit().entryTransition() }
            if let note = info.shipment.note?.whenFilled { Text(note).entryTransition() }
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.opacity)
        .ledgerAnimation(value: info)
        .ledgerAnimation(value: status)
    }
}

struct ShipmentStackButton: View {
    let stack: ShipmentStackState
    let copies: [ShipmentCopy]
    let covers: CoverLoader?
    let lastSynced: Date?
    let toggle: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var side = 34

    var body: some View {
        Button(action: toggle) {
            HStack {
                HStack(spacing: -side / 3) {
                    ForEach(stack.preview(in: copies), id: \.record.id) { copy in
                        ArtworkView(source: copy.record.cover.map(ArtworkReference.cover), label: "封面",
                                    loader: covers, lastSynced: lastSynced, side: side)
                    }
                }
                .accessibilityHidden(true)
                let remaining = stack.remaining(in: copies)
                if remaining > 0 { Text("+\(remaining)").accessibilityHidden(true).entryTransition() }
                Spacer()
                Image(systemName: stack.expanded ? "chevron.up" : "chevron.down")
                    .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(stack.expanded ? "收起专辑列表" : "展开 \(copies.count) 张专辑")
        .accessibilityValue(stack.expanded ? "已展开" : "已收起")
        .ledgerAnimation(value: stack)
        .ledgerAnimation(value: copies)
    }
}
