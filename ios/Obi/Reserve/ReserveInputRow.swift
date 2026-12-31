// 委托表单共用的行式输入，对照 web/src/forms/{ReservationForms,ReserveDeposit}.tsx。
import SwiftUI

struct ReserveInputRow: View {
    let title: String
    @Binding var value: String
    var prompt = ""
    var axis: Axis = .horizontal
    var unit: String?
    var requestFocus: (() -> Bool)?
    @FocusState private var focused: Bool

    var body: some View {
        LabeledContent {
            if unit != nil {
                ExchangeAmount(title: title, value: $value, placeholder: prompt).focused($focused)
            } else {
                TextField(title, text: $value, prompt: Text(prompt), axis: axis)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .focused($focused)
                    .accessibilityLabel(title)
                    .onAppear { if requestFocus?() == true { focused = true } }
            }
        } label: {
            Text(title).accessibilityHidden(true)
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
    var prompt = "未定"
    @Binding var value: String
    @State private var input: String?

    var body: some View {
        ReserveInputRow(title: title, value: Binding(get: { input ?? value }, set: { raw in
            input = raw
            value = raw.replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: ".")
        }), prompt: prompt, unit: "元")
    }
}

/// 行组外的一句说明。
struct ReserveHint: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).obiType(.caption).foregroundStyle(ObiInk.muted).contentTransition(.opacity)
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2)
    }
}
