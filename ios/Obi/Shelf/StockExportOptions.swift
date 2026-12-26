// 导出清单的各段张数、开关、定价（算价示例 + 人工费 + 利润）、页脚说明与合计，对照 web/src/forms/ExportListForm.{tsx,css}。
import ObiCore
import ObiSync
import SwiftUI

struct StockExportOptions: View {
    let sections: [StockSection]
    let customer: Bool
    /// 算价示例用的副本（与「调整个别价格」同一批）。
    let priced: [Record]
    @Binding var price: Bool
    @Binding var cost: Bool
    @Binding var photos: Bool
    @Binding var profit: String
    @Binding var rate: String
    @Binding var fee: String

    // 分组（2026-12-26 用户：设置想直观，但现在看起来乱）：「清单上显示」三个开关 →「定价」（算价示例 + 人工费一行 + 利润一行，
    // 售价或成本打开才出现）。公式说明换成会跟着变的示例；金额的円 / 元换成一颗小单位钮。页脚说明挪到最后（StockExportFooter）。
    var body: some View {
        Section {
            toggle("售价", "显示售价", $price)
            toggle("对外成本", "显示成本", $cost)
            if !customer { toggle("实物照片", "附实物照片", $photos) }
        } header: {
            VStack(alignment: .leading, spacing: 16) {
                counts
                group("清单上显示")
            }
            .obiFormMargin(bottom: 6)
        }
        if price || cost {
            Section {
                ExportPriceChain(example: example, showPrice: price, missing: customer ? "待定" : "询价")
                LabeledContent("人工费") {
                    HStack(spacing: 4) {
                        Text("成本 ×").obiType(.control).foregroundStyle(ObiInk.muted)
                        TextField("0", text: $rate).accessibilityLabel("人工费占成本的百分比").keyboardType(.numberPad)
                            .overwriteOnFocus()
                            .multilineTextAlignment(.trailing).monospacedDigit().frame(width: 40)
                        Text("% +").obiType(.control).foregroundStyle(ObiInk.muted)
                        ExchangeAmount(title: "每张固定人工费", value: $fee, whole: true, compactUnit: true).frame(width: 96)
                    }
                }
                if price { amount("每张利润", $profit).entryTransition() }
            } header: { group("定价").obiFormMargin(bottom: 6) }
            .entryTransition()
        }
    }

    private var example: PriceExample? {
        PriceExample(priced, rate: Decimal(string: rate) ?? 0, fee: Decimal(string: fee) ?? 0, profit: Decimal(string: profit) ?? 0)
    }

    private func group(_ title: String) -> some View {
        Text(title).obiType(.caption, .semibold).foregroundStyle(ObiInk.muted).textCase(nil)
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

    private func toggle(_ title: String, _ label: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(title).obiType(.control, .medium).foregroundStyle(ObiInk.muted) }.tint(ObiInk.yellow)
            .accessibilityLabel(label)
    }

    private func amount(_ title: String, _ text: Binding<String>) -> some View {
        LabeledContent(title) { ExchangeAmount(title: title, value: text, whole: true, compactUnit: true).frame(width: 120) }
    }
}

/// 页脚说明（每页底部），排在导出面板最后。
struct StockExportFooter: View {
    @Binding var footer: String

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("页脚说明（每页底部）").obiType(.control, .medium).foregroundStyle(ObiInk.muted).accessibilityHidden(true)
                TextField("如：微信 xxx，价格 12 月内有效", text: $footer).obiType(.body).accessibilityLabel("页脚说明")
            }
            .padding(.vertical, 4)
        }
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
