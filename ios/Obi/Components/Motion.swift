// 统一原生列表和状态变化的过渡，减少动态效果时立即更新布局。
import SwiftUI

/// 固定尺寸内的内容切换，启用减少动态效果时也可使用。
enum LedgerMotion {
    static let stack = WebMotion.stack
    static let swipe = Animation.timingCurve(0.2, 0.8, 0.3, 1, duration: 0.28)
    static let slide = WebMotion.slide
    /// 短淡入淡出，仅作用于透明度或淡入淡出的转场。
    static let fade = Animation.easeOut(duration: 0.15)
    /// 表单和列表共用的布局过渡。
    static let layout = WebMotion.layout
    static let press = WebMotion.press
}

private struct LedgerAnimation<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: Value

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : LedgerMotion.layout, value: value)
    }
}

extension View {
    func ledgerAnimation(value: some Equatable) -> some View {
        modifier(LedgerAnimation(value: value))
    }
}

private struct EntryTransition: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(reduceMotion ? .opacity.animation(LedgerMotion.fade) : .opacity)
    }
}

extension View {
    /// 录入和入库交接转场。减少动态效果时只淡入淡出。
    func entryTransition() -> some View { modifier(EntryTransition()) }
}
