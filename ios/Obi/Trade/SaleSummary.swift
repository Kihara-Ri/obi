// 交易表单的渠道快捷块、到手预览和金额摘要，对照 web/src/forms/SaleForm.tsx 与 fields.css 的 .sale-preview。
import ObiReserve
import ObiTrade
import SwiftUI

struct SaleChannelRows: View {
    let form: SaleFormModel
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        LabeledContent {
            ObiWrap {
                ForEach(form.channels, id: \.self) { channel in
                    Button(channel) {
                        ObiHaptics.selection(from: form.draft.channel, to: channel)
                        form.selectChannel(channel)
                    }
                    .buttonStyle(ObiChipStyle(on: channel == form.draft.channel && !form.showsCustomChannel))
                }
                Button("＋") { withAnimation(reduced ? nil : LedgerMotion.layout) { form.showsCustomChannel.toggle() } }
                    .buttonStyle(ObiChipStyle(on: form.showsCustomChannel))
                    .accessibilityLabel("自定义渠道")
            }
        } label: { Text("渠道") }
            .ledgerAnimation(value: form.channels)
        if form.showsCustomChannel {
            TradeTextField(title: "自定义", prompt: "输入渠道名称", value: form.draft.channel, focusOnOpen: true, edit: form.setCustomChannel)
                .entryTransition()
        }
    }
}

struct SaleSummary: View {
    let form: SaleFormModel
    let delivery: ReserveDelivery?
    let preview: SalePreview?
    let acquisition: Bool
    let rateLine: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let delivery {
                Text(delivery.line(gross: preview?.gross)).obiType(.filter).foregroundStyle(ObiInk.muted)
                    .contentTransition(.opacity).padding(.horizontal, 2)
            }
            if let rateLine {
                Text(rateLine).obiType(.filter).foregroundStyle(ObiInk.muted).contentTransition(.opacity)
                    .dashedNote(vertical: 7).entryTransition()
            }
            VStack(alignment: .leading, spacing: 4) {
                amounts
                Text("买家签收、钱款到账后点「确认收货」转为已售出；\(form.showsPlatformFee ? "平台扣费和运费" : "运费")之后仍可修改。")
                    .obiType(.metadata).contentTransition(.opacity)
            }
            .foregroundStyle(ObiInk.muted).dashedNote(vertical: 9)
        }
        .fixedSize(horizontal: false, vertical: true)
        .ledgerAnimation(value: preview)
        .ledgerAnimation(value: rateLine)
    }

    private var amounts: some View {
        let unknown = acquisition && form.records.contains { $0.cost == nil }
        return TradeAmountLine(net: preview?.net, netLabel: "预计到手", profit: acquisition ? preview?.profit : nil,
                               profitLabel: "预估利润", missing: unknown ? "成本待补，利润稍后自动补齐" : nil,
                               suffix: form.isBundle ? "扣费、运费、打包费按张数平摊" : nil)
    }
}

/// 到手和利润连成一行。单个文本自然折行，数字变大或字号调大时不会截断。
struct TradeAmountLine: View {
    let net: Decimal?
    let netLabel: String
    let profit: Decimal?
    let profitLabel: String
    /// 成本未知时代替利润。
    var missing: String?
    var suffix: String?

    var body: some View {
        var line = AttributedString(TradePresentation.amount(net))
        line.font = .system(size: large, weight: .bold)
        line.foregroundColor = ObiInk.text
        line += AttributedString(" " + netLabel)
        if let missing {
            line += AttributedString(" · " + missing)
        } else if let profit {
            line += AttributedString(" · \(profitLabel) ")
            var value = AttributedString(TradePresentation.amount(profit))
            value.foregroundColor = profit < 0 ? ObiInk.red : ObiInk.green
            value.font = .system(size: hint, weight: .semibold)
            line += value
        }
        if let suffix { line += AttributedString(" · " + suffix) }
        return Text(line).obiType(.filter).monospacedDigit().contentTransition(.opacity)
            .ledgerAnimation(value: net).ledgerAnimation(value: profit)
    }

    @ScaledMetric(relativeTo: .body) private var large = ObiType.page.rawValue
    @ScaledMetric(relativeTo: .body) private var hint = ObiType.filter.rawValue
}

extension View {
    /// 虚线框里是算出来的数字，不是输入。
    func dashedNote(vertical: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: WebMetric.smallRadius)
        return frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 13).padding(.vertical, vertical)
            .background(ObiInk.track, in: shape)
            .overlay { shape.strokeBorder(ObiInk.strongLine, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
    }
}
