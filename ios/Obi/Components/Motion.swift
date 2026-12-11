// 统一原生列表和状态变化的过渡，减少动态效果时立即更新布局。
import SwiftUI

private struct LedgerAnimation<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: Value

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : .smooth, value: value)
    }
}

extension View {
    func ledgerAnimation(value: some Equatable) -> some View {
        modifier(LedgerAnimation(value: value))
    }
}
