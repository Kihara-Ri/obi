// 包裹显示已入账金额及原生展开按钮，对照 web/src/pages/ShipmentCard.tsx 和 ShipmentStack.tsx。
import ObiFlow
import SwiftUI

struct ShipmentFacts: View {
    let info: ShipmentPresentation
    let status: String
    let copies: [ShipmentCopy]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(info.method).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                if let batch = info.batch { Text(batch).obiBadge(ObiInk.text).entryTransition() }
                Text(status).obiBadge(info.shipment.status == "arrived" ? ObiInk.green : ObiInk.blue)
            }
            // 发货日期与张数改成图标短句，备注单独一行。
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 14) {
                    if let date = info.shipment.date { meta("calendar", date + " 发货").entryTransition() }
                    meta("rectangle.stack", "\(info.count) 张")
                }
                if let note = info.shipment.note?.whenFilled {
                    meta("text.quote", note).foregroundStyle(ObiInk.faint).entryTransition()
                }
            }
            ShipmentCosts(freight: info.freightLines, packing: info.packingLines, duty: info.dutyLines, perCopy: info.perCopy(copies))
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.opacity)
        .ledgerAnimation(value: info)
        .ledgerAnimation(value: status)
    }

    private func meta(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: symbol).imageScale(.small).foregroundStyle(ObiInk.faint).accessibilityHidden(true)
            Text(text).monospacedDigit()
        }
        .obiType(.caption).foregroundStyle(ObiInk.muted)
    }
}

// 运费、打包费和每张分摊并排的金额区：小标签、粗体主金额、日元包裹再加折合人民币。
struct ShipmentCosts: View {
    let freight: AmountLines
    let packing: AmountLines?
    let duty: AmountLines?
    let perCopy: PerCopyShare?

    var body: some View {
        VStack(alignment: .leading) {
            if let duty { cell("关税", duty, first: true).transition(.opacity) }
            HStack(alignment: .top, spacing: 0) {
            cell("运费", freight, first: true)
            if let packing {
                divider
                cell("打包", packing, first: false).transition(.opacity)
            }
            if let perCopy {
                divider
                cell(perCopy.approximate ? "每张约" : "每张", perCopy.lines, first: false).transition(.opacity)
            }
        }
        }
        .ledgerAnimation(value: duty)
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(ObiInk.track, in: RoundedRectangle(cornerRadius: 10))
        .fixedSize(horizontal: false, vertical: true)
        .ledgerAnimation(value: freight)
        .ledgerAnimation(value: packing)
        .ledgerAnimation(value: perCopy)
    }

    private var divider: some View {
        Rectangle().fill(ObiInk.line).frame(width: 1).padding(.vertical, 2).transition(.opacity)
    }

    // 三格时宽度不够，折合金额自动换到主金额下方。
    private func cell(_ label: String, _ amount: AmountLines, first: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).obiType(.detail, .medium).foregroundStyle(ObiInk.muted)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 5) { amountText(amount) }
                VStack(alignment: .leading, spacing: 1) { amountText(amount) }
            }
            .monospacedDigit().contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, first ? 0 : 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label + " " + amount.main + (amount.converted.map { "，" + $0 } ?? ""))
    }

    @ViewBuilder private func amountText(_ amount: AmountLines) -> some View {
        Text(amount.main).obiType(.row, .semibold).foregroundStyle(ObiInk.text).lineLimit(1)
        if let converted = amount.converted {
            Text(converted).obiType(.caption).foregroundStyle(ObiInk.muted).lineLimit(1).entryTransition()
        }
    }
}

struct ShipmentStackButton: View {
    let stack: ShipmentStackState
    let copies: [ShipmentCopy]
    let covers: CoverLoader?
    let lastSynced: Date?
    let toggle: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var side: CGFloat { stack.expanded ? 28 : 64 }

    var body: some View {
        Button(action: toggle) {
            HStack {
                HStack(spacing: stack.expanded ? -18 : -42) {
                    ForEach(Array(stack.preview(in: copies).enumerated()), id: \.element.record.id) { index, copy in
                        ArtworkView(source: copy.record.cover.map(ArtworkReference.cover), label: "封面",
                                    loader: covers, lastSynced: lastSynced, side: side, radius: stack.expanded ? 4 : 6)
                            .orderPosition(record: copy.record.id, page: .transit)
                            .background(ObiInk.panel, in: RoundedRectangle(cornerRadius: stack.expanded ? 4 : 6))
                            .overlay { RoundedRectangle(cornerRadius: stack.expanded ? 4 : 6).strokeBorder(ObiInk.line) }
                            .shadow(color: ObiInk.scrim.opacity(0.13), radius: 3, x: 2)
                            .rotationEffect(.degrees(stack.expanded ? 0 : Double(index - 2) * 1.2))
                            .offset(y: stack.expanded ? 0 : CGFloat(index)).zIndex(Double(5 - index))
                    }
                }
                .accessibilityHidden(true)
                let remaining = stack.remaining(in: copies)
                if remaining > 0 { Text("+\(remaining)").accessibilityHidden(true).entryTransition() }
                Spacer()
                Image(systemName: "chevron.down").rotationEffect(.degrees(stack.expanded ? 180 : 0))
            }
            .padding(.horizontal, 4).padding(.vertical, 6).frame(minHeight: 44)
            .foregroundStyle(ObiInk.muted).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(stack.expanded ? "收起专辑列表" : "展开 \(copies.count) 张专辑")
        .accessibilityValue(stack.expanded ? "已展开" : "已收起")
        .animation(reduceMotion ? nil : LedgerMotion.stack, value: stack.expanded)
        .ledgerAnimation(value: copies)
    }
}

// 保持同一个内容树，让反向操作直接从当前高度收放。
struct ShipmentContents: View {
    let copies: [ShipmentCopy]
    let info: ShipmentPresentation
    let covers: CoverLoader?
    let lastSynced: Date?
    let expanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(copies, id: \.record.id) { copy in
                OrderAlbum(record: copy.record, covers: covers, lastSynced: lastSynced,
                           iconOnly: info.shipment.status != "arrived") { EmptyView() }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(height: expanded ? nil : 0, alignment: .top)
        .clipped().opacity(expanded ? 1 : 0)
        .allowsHitTesting(expanded).accessibilityHidden(!expanded)
        .ledgerAnimation(value: copies)
    }
}
