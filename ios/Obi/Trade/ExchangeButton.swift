// 金额输入统一使用行内分段。原币单据直写币种，固定记账单位在金额数字下方显示折算值。
import ObiCore
import ObiFlow
import SwiftUI

extension EnvironmentValues {
    @Entry var exchangeDay: String?
    @Entry var bookedRate: Decimal?
}

struct CurrencySeg: View {
    let title: String
    @Binding var selection: Currency

    var body: some View {
        Picker(title + "币种", selection: $selection) {
            Text("円").tag(Currency.jpy)
            Text("元").tag(Currency.cny)
        }
        .pickerStyle(.segmented)
        .frame(width: 92)
    }
}

struct ExchangeAmount: View {
    let title: String
    @Binding var value: String
    var target: Currency = .cny
    var direct: Binding<Currency>?
    var whole = false
    var placeholder = "0"
    @Environment(\.tradeContext) private var context
    @Environment(\.exchangeDay) private var date
    @Environment(\.bookedRate) private var frozen
    @State private var raw: String?
    @State private var rate: Decimal?
    @State private var loading = false
    @State private var hintInset: CGFloat = 0
    @State private var unavailable = false

    private var day: String { date?.whenFilled ?? FlowDay.today() }
    private var source: Currency {
        direct?.wrappedValue ?? (raw == nil && !loading ? target : (target == .jpy ? .cny : .jpy))
    }
    private var hint: String? {
        if loading { return "查询汇率…" }
        if unavailable { return "暂无可靠汇率" }
        guard let raw, !raw.isEmpty, raw != "0" else { return nil }
        return "≈ " + value + (target == .jpy ? " 円" : " 元")
    }

    var body: some View {
        Grid(alignment: .trailing, horizontalSpacing: 6, verticalSpacing: 2) {
            GridRow {
                TextField(placeholder, text: Binding(get: { raw ?? value }, set: edit))
                    .accessibilityLabel(title + (source == .jpy ? "（日元）" : "（人民币）"))
                    .multilineTextAlignment(.trailing)
                    .keyboardType(source == .jpy || (whole && raw == nil) ? .numberPad : .decimalPad)
                    .overwriteOnFocus()
                    .disabled(loading)
                    .monospacedDigit()
                    .autocorrectionDisabled()
                    .background {
                        if let raw {
                            GeometryReader { field in
                                let width = field.size.width
                                Text(raw).monospacedDigit().fixedSize().hidden()
                                    .onGeometryChange(for: CGFloat.self) {
                                        max(0, width - $0.size.width)
                                    } action: { hintInset = $0 }
                            }
                        }
                    }
                CurrencySeg(title: title, selection: direct ?? Binding(get: { source }, set: select))
            }
            if let hint {
                GridRow {
                    Text(hint).obiType(.caption).foregroundStyle(ObiInk.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, raw == nil ? 0 : hintInset)
                        .gridCellColumns(2)
                        .gridCellUnsizedAxes(.horizontal)
                }
                .contentTransition(.opacity).entryTransition()
            }
        }
        .ledgerAnimation(value: hintInset)
        .ledgerAnimation(value: hint)
        .task(id: loading) {
            guard loading else { return }
            var result = frozen
            if result == nil, let client = context?.ledger.apiClient {
                result = await ShipmentRateService(client: client).quote(for: day, online: true)?.rate?.decimal
            }
            guard !Task.isCancelled, loading else { return }
            loading = false
            guard let result, result > 0 else { unavailable = true; return }
            rate = result
            let text = value
            raw = ""
            edit(text)
        }
        .onChange(of: day) { reset() }
        .onChange(of: target) { reset() }
    }

    private func reset() {
        loading = false
        raw = nil
        unavailable = false
        rate = nil
    }

    private func select(_ unit: Currency) {
        guard unit != source else { return }
        if unit == target {
            let previous = raw
            reset()
            if let previous { edit(previous) }
        } else {
            unavailable = false
            loading = true
        }
    }

    private func edit(_ text: String) {
        var input = text.replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: ".")
        if source == .jpy || (whole && raw == nil) {
            input = String(input.prefix { $0 != "." }.filter { "0123456789".contains($0) })
        }
        guard raw != nil, let rate else { value = input; return }
        if input.isEmpty { raw = ""; value = ""; return }
        guard input.wholeMatch(of: /[0-9]{1,10}(\.[0-9]{0,2})?/) != nil,
              let amount = Decimal(string: input, locale: Locale(identifier: "en_US_POSIX")) else { return }
        var converted = target == .cny ? amount * rate / 100 : amount * 100 / rate
        var rounded = Decimal.zero
        NSDecimalRound(&rounded, &converted, target == .cny && !whole ? 2 : 0, .plain)
        raw = input
        value = NSDecimalNumber(decimal: rounded).stringValue
    }
}
