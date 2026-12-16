// 自绘控件在操作确认时调用。不要监听模型变化，避免恢复状态、同步与自动巡游触发反馈。
import UIKit

@MainActor
enum ObiHaptics {
    static func selection<Value: Equatable>(from old: Value, to new: Value, emit: @MainActor () -> Void = tick) {
        if old != new { emit() }
    }

    static func tick() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func press() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
