// 委托交付时，已定好定金的专辑直接按定金成交，点一下才换成输入框，对照 web/src/forms/PaidPrice.tsx。
import ObiCore
import SwiftUI

struct PaidPrice<Input: View>: View {
    let title: String
    /// 按定金成交的金额，nil 时显示输入框。
    let amount: String?
    /// 还要收的尾款，nil = 定金即全款。
    var due: String? = nil
    let reopen: () -> Void
    @ViewBuilder let input: Input
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        ZStack(alignment: .trailing) {
            if let amount {
                let text = TradePresentation.amount(Money(amount)?.decimal)
                let hint = due.map { "尾款 " + TradePresentation.amount(Money($0)?.decimal) } ?? "定金已结"
                Button {
                    withAnimation(reduced ? nil : LedgerMotion.layout) { reopen() }
                } label: {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(text).obiType(.body, .bold).foregroundStyle(ObiInk.text).monospacedDigit()
                        Text(hint).obiType(.caption).foregroundStyle(ObiInk.muted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title)：\(text)，\(hint)")
                .accessibilityHint("点按修改")
                .transition(.opacity)
            } else {
                input.focused($focused).transition(.opacity)
            }
        }
        .ledgerAnimation(value: amount)
        .onChange(of: amount) { _, next in if next == nil { focused = true } }
    }
}
