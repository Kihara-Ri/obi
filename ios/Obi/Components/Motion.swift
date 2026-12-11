// 统一原生列表和状态变化的过渡，减少动态效果时立即更新布局。
import SwiftUI

/// 固定尺寸内的内容切换，启用减少动态效果时也可使用。
enum LedgerMotion {
    /// 短淡入淡出，仅作用于透明度或淡入淡出的转场。
    static let fade = Animation.easeOut(duration: 0.15)
}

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
