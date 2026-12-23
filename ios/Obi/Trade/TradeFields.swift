// 原生交易表单的金额、日期和多行文字控件，对照 web/src/forms/{SaleForm,SalePrices,ConfirmForm}.tsx。
import ObiCore
import ObiTrade
import SwiftUI

struct TradeValue: View {
    let title: String
    let value: String

    init(_ title: String, _ value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(title).fixedSize()
                Spacer()
                valueText.fixedSize()
            }
            VStack(alignment: .leading) {
                Text(title)
                valueText.fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .ledgerAnimation(value: value)
    }

    private var valueText: some View {
        Text(value).foregroundStyle(.secondary).monospacedDigit().contentTransition(.opacity)
    }
}

struct TradeAmountField: View {
    let title: String
    let currency: Currency
    let integer: Bool
    var placeholder = "0.00"
    var reset = 0
    let value: String
    let edit: (String) -> Void
    var direct: Binding<Currency>?

    var body: some View {
        LabeledContent(title) {
            TradeAmountInput(title: title, currency: currency, integer: integer, placeholder: placeholder,
                             reset: reset, value: value, edit: edit, direct: direct)
        }
    }
}

/// 不带行标题的金额输入，合单逐张定价直接放在专辑右侧。
struct TradeAmountInput: View {
    let title: String
    let currency: Currency
    let integer: Bool
    var placeholder = "0.00"
    var reset = 0
    let value: String
    let edit: (String) -> Void
    var direct: Binding<Currency>?
    @State private var input: String?

    var body: some View {
        ExchangeAmount(title: title, value: Binding(get: { input ?? value }, set: update),
                       target: currency, direct: direct,
                       placeholder: currency == .jpy && placeholder == "0.00" ? "0" : placeholder)
        .onChange(of: reset) { input = nil }
        .ledgerAnimation(value: currency)
    }

    private func update(_ raw: String) {
        let text = integer ? TradeRules.editedAmount(raw, integer: true, zeroOnEmpty: false) : raw
        input = text
        edit(text)
    }
}

struct TradeTextField: View {
    let title: String
    var prompt = ""
    let value: String
    var multiline = false
    let edit: (String) -> Void

    @State private var input: String?

    var body: some View {
        LabeledContent {
            TextField(title, text: Binding(get: { input ?? value }, set: { input = $0; edit($0) }),
                      prompt: Text(prompt), axis: multiline ? .vertical : .horizontal)
                .multilineTextAlignment(.trailing)
                .accessibilityLabel(title)
                .autocorrectionDisabled()
        } label: { Text(title).accessibilityHidden(true) }
        .ledgerAnimation(value: input)
        .ledgerAnimation(value: title)
    }
}

struct TradeDateField: View {
    let title: String
    @Binding var day: String
    @State private var choosingDate = false

    var body: some View {
        VStack(alignment: .leading) {
            TradeValue(title, day)
            Menu("选择\(title)") {
                Button("今天") { day = TradeRules.today(); choosingDate = false }
                Button("昨天") {
                    if let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: .now) {
                        day = TradeRules.today(now: yesterday)
                    }
                    choosingDate = false
                }
                Button(choosingDate ? "收起日期选择" : "选日期") { choosingDate.toggle() }
            }
            if choosingDate {
                DatePicker(title, selection: Binding(
                    get: { EntryPurchaseDay.parse(day) ?? .now },
                    set: { day = TradeRules.today(now: $0) }
                ), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .entryTransition()
            }
        }
        .ledgerAnimation(value: choosingDate)
    }
}
