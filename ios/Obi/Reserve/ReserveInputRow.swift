// 委托表单共用的行式输入，对照 web/src/forms/{ReservationForms,ReserveDeposit}.tsx。
import SwiftUI

struct ReserveInputRow: View {
    let title: String
    @Binding var value: String
    var prompt = ""
    var axis: Axis = .horizontal
    var unit: String?
    @FocusState private var focused: Bool

    var body: some View {
        LabeledContent {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                TextField(title, text: $value, prompt: Text(prompt), axis: axis)
                    .autocorrectionDisabled()
                    .keyboardType(unit == nil ? .default : .decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .focused($focused)
                    .accessibilityLabel(unit.map { "\(title)（\($0)）" } ?? title)
                if let unit {
                    Text(unit).foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
        } label: {
            Text(title).foregroundStyle(.primary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .background {
            Color.clear.contentShape(Rectangle())
                .onTapGesture { focused = true }
        }
        .ledgerAnimation(value: axis == .vertical ? value : "")
    }
}

struct ReserveDepositRow: View {
    var title = "定金"
    @Binding var value: String
    @State private var input: String?

    var body: some View {
        ReserveInputRow(title: title, value: Binding(get: { input ?? value }, set: { raw in
            input = raw
            value = raw.replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: ".")
        }), prompt: "未定", unit: "元")
    }
}
