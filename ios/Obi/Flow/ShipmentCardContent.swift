// 包裹的批次、日期和已入账金额，对照 web/src/pages/ShipmentCard.tsx。
import ObiCore
import ObiFlow
import SwiftUI

struct ShipmentFacts: View {
    let info: ShipmentPresentation
    let status: String
    let copies: [ShipmentCopy]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 批次和签收标签各自不换行，一行放不下时整枚换到下一行。
            TagLines(gap: 6, centered: true) {
                Text(info.method).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                if let batch = info.batch { Text(batch).lineLimit(1).obiBadge(ObiInk.text).entryTransition() }
                Text(status).lineLimit(1).obiBadge(info.shipment.status == "arrived" ? ObiInk.green : ObiInk.blue)
            }
            // 发货日期与张数改成图标短句，备注单独一行。
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 14) {
                    if let date = info.shipment.date { meta("calendar", LedgerDate.day(date) + "发货").entryTransition() }
                    meta(.web(.stack), "\(info.count) 张")
                }
                if let note = info.shipment.note?.whenFilled {
                    meta(.web(.quote), note).foregroundStyle(ObiInk.faint).entryTransition()
                }
            }
            ShipmentCosts(freight: info.freightLines, packing: info.packingLines, duty: info.dutyLines, perCopy: info.perCopy(copies))
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.opacity)
        .ledgerAnimation(value: info)
        .ledgerAnimation(value: status)
    }

    private func meta(_ glyph: ObiGlyph, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            ObiIcon(glyph, 14).foregroundStyle(ObiInk.faint)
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
            FitRow(gap: 5, lineGap: 1) { amountText(amount) }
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
