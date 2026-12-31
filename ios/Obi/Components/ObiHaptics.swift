// 自绘控件在操作确认时调用。不要监听模型变化，避免恢复状态、同步与自动巡游触发反馈。
import UIKit

@MainActor
enum ObiHaptics {
    static func selection<Value: Equatable>(from old: Value, to new: Value, emit: @MainActor () -> Void = tick) {
        if old != new { emit() }
    }

    /// 点选、展开收起、卡片上的操作按钮。
    static func tick() { light.impactOccurred(); light.prepare() }

    /// 切换底栏、翻面、删除和放弃这类分量更重的动作。
    static func press() { medium.impactOccurred(); medium.prepare() }

    /// 连续滑动时逐格经过，保持最轻，避免手里一直在敲。
    static func scrub() { detent.selectionChanged(); detent.prepare() }

    // 生成器常驻并预热：现建现用时第一下偏弱，偶尔丢失。
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let detent = UISelectionFeedbackGenerator()
}
