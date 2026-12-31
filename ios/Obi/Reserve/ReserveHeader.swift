// 「想要」和「委托」的顶栏：返回、标题、右侧动作，委托多于一人时带客户切换胶囊。
import SwiftUI

struct ReserveHeader<Chips: View>: View {
    let title: String
    let action: String
    let waiting: Bool
    let back: () -> Void
    let add: () -> Void
    @ViewBuilder let chips: Chips

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(title).obiType(.page, .semibold).headerLabel()
                HStack {
                    Button(action: back) {
                        HStack(spacing: 4) { Image(systemName: "chevron.left"); Text("更多") }.obiType(.row, .medium).headerLabel().frame(height: 44)
                    }
                    Spacer()
                    Button(action, action: add)
                        .disabled(waiting).contentTransition(.opacity)
                        .padding(.horizontal, 14).frame(height: 40).obiFloating()
                }
            }.buttonStyle(.plain).obiType(.body, .medium).padding(.horizontal, 16).frame(height: 64)
                .foregroundStyle(ObiInk.text).headerShield()
            chips
        }
    }
}
