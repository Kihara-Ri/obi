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

    @State private var input: String?

    var body: some View {
        VStack(alignment: .leading) {
            Text("\(title)（\(currency == .jpy ? "円" : "元")）")
            TextField(currency == .jpy && placeholder == "0.00" ? "0" : placeholder,
                      text: Binding(get: { input ?? value }, set: update))
                .accessibilityLabel("\(title)（\(currency == .jpy ? "日元" : "人民币")）")
                .keyboardType(integer ? .numberPad : .decimalPad)
                .monospacedDigit()
                .autocorrectionDisabled()
        }
        .onChange(of: reset) { input = nil }
        .ledgerAnimation(value: currency)
    }

    private func update(_ raw: String) {
        let separator = Locale.current.decimalSeparator ?? "."
        let normalized = raw.replacingOccurrences(of: separator, with: ".")
        if integer && !normalized.allSatisfy({ "0123456789".contains($0) }) {
            let whole = TradeRules.editedAmount(normalized, integer: true, zeroOnEmpty: false)
            input = whole
            edit(whole)
        } else {
            input = raw
            edit(normalized)
        }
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
        VStack(alignment: .leading) {
            Text(title)
            TextField(title, text: Binding(get: { input ?? value }, set: { input = $0; edit($0) }),
                      prompt: Text(prompt), axis: multiline ? .vertical : .horizontal)
                .accessibilityLabel(title)
                .autocorrectionDisabled()
        }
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
