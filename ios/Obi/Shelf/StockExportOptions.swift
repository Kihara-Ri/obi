// 导出清单的各段张数、开关、人工费、页脚说明与合计，对照 web/src/forms/ExportListForm.{tsx,css}。
import ObiSync
import SwiftUI

struct StockExportOptions: View {
    let sections: [StockSection]
    let customer: Bool
    @Binding var price: Bool
    @Binding var cost: Bool
    @Binding var photos: Bool
    @Binding var profit: String
    @Binding var rate: String
    @Binding var fee: String
    @Binding var footer: String

    var body: some View {
        Section {
            toggle("显示售价", $price)
            if price { amount("每张利润", $profit).entryTransition() }
            toggle("显示成本", $cost)
            if !customer { toggle("附实物照片", $photos) }
            if price || cost {
                LabeledContent("人工费比例") {
                    HStack(spacing: 4) {
                        Text("成本 ×").obiType(.control).foregroundStyle(ObiInk.muted)
                        TextField("0", text: $rate).accessibilityLabel("人工费占成本的百分比").keyboardType(.numberPad)
                            .overwriteOnFocus()
                            .multilineTextAlignment(.trailing).monospacedDigit().frame(width: 48)
                        Text("%").obiType(.control).foregroundStyle(ObiInk.muted)
                    }
                }
                .entryTransition()
                amount("每张固定人工费", $fee).entryTransition()
            }
        } header: { counts.obiFormMargin(bottom: 12) }
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("页脚说明（每页底部）").obiType(.control, .medium).foregroundStyle(ObiInk.muted).accessibilityHidden(true)
                TextField("如：微信 xxx，价格 12 月内有效", text: $footer).obiType(.body).accessibilityLabel("页脚说明")
            }
            .padding(.vertical, 4)
        } footer: {
            if price || cost {
                Text("对外成本 = 成本 + 人工费，售价 = 对外成本 + 利润，都进到整元。清单上的「成本」是对外成本。成本待补的写「"
                     + (customer ? "待定" : "询价") + "」")
                    .obiType(.caption).foregroundStyle(ObiInk.muted).obiFormMargin(top: 8).entryTransition()
            }
        }
    }

    private var counts: some View {
        ObiWrap(gap: 8, leading: true) {
            ForEach(sections) { section in
                HStack(spacing: 6) {
                    Circle().fill(tone(section.id)).frame(width: 8, height: 8).accessibilityHidden(true)
                    Text(section.id)
                    Text(String(section.rows.count)).fontWeight(.semibold).monospacedDigit().contentTransition(.numericText())
                }
                .modifier(CountPill())
            }
            if sections.isEmpty { Text("没有可以列出的专辑").modifier(CountPill()) }
        }
    }

    private func tone(_ id: String) -> Color {
        switch id {
        case "国内现货", "已到货": ObiInk.green
        case "在途", "已买到": ObiInk.warning
        default: ObiInk.faint
        }
    }

    private func toggle(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(title).obiType(.control, .medium).foregroundStyle(ObiInk.muted) }.tint(ObiInk.yellow)
    }

    private func amount(_ title: String, _ text: Binding<String>) -> some View {
        LabeledContent(title) { ExchangeAmount(title: title, value: text, whole: true) }
    }
}

private struct CountPill: ViewModifier {
    func body(content: Content) -> some View {
        content.obiType(.filter).foregroundStyle(ObiInk.text).padding(.horizontal, 12).padding(.vertical, 6)
            .background(ObiInk.track, in: Capsule()).accessibilityElement(children: .combine)
    }
}

/// 委托清单的合计、已付定金和还需支付。
struct StockTotals: View {
    let rows: [(label: String, value: String)]

    var body: some View {
        Section {
            ForEach(rows, id: \.label) { row in
                let strong = row.label == "还需支付"
                HStack {
                    Text(row.label).obiType(strong ? .body : .filter, strong ? .semibold : .regular)
                        .foregroundStyle(strong ? ObiInk.text : ObiInk.muted)
                    Spacer()
                    Text(row.value).obiType(strong ? .page : .filter, .semibold).foregroundStyle(ObiInk.text)
                        .monospacedDigit().contentTransition(.numericText())
                }
                .accessibilityElement(children: .combine).entryTransition()
            }
        }
        .entryTransition()
    }
}
