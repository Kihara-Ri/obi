// 主页面切到哪一页、何时开始切。状态经引用往下传，只有真正要动的那一层刷新，页面内容不重新布局。
// 画面怎么动见 LedgerPageMotion。
import SwiftUI

// 首次布局可能比整段动画还慢。两页和顶栏在切换任务开始后才共用同一帧时钟。
@MainActor final class PagePlayback: Equatable {
    nonisolated init() {}
    nonisolated static func == (lhs: PagePlayback, rhs: PagePlayback) -> Bool { lhs === rhs }

    private var origin: Date?
    func begin(at date: Date) { if origin == nil { origin = date } }
    func elapsed(at date: Date) -> Double {
        guard let origin else { return 0 }
        return max(0, date.timeIntervalSince(origin) * 1000)
    }
}

struct LedgerLayer: Equatable {
    let active: Bool
    let side: CGFloat
    let visible: Bool
    let start: PagePlayback?

    init(page: LedgerPage, from: LedgerPage, to: LedgerPage, start: PagePlayback? = nil) {
        self.start = start
        active = page == to
        // 与网页清除上一次快照一致，任何时刻只让当次的出场页与入场页参与合成。
        visible = page == from || active
        let reference = page == to ? from : to
        side = page.rawValue < reference.rawValue ? -1 : 1
    }

    static let stationary = Self(page: .stock, from: .stock, to: .stock)
}

/// 当前切到哪一页。放在引用里往下传：直接写进环境值的话，切页开始和结束时每个列表单元格都会重新布局。
@MainActor @Observable final class LedgerStage {
    var pages = PageHandoff()
    /// 开屏退场后主页面从略小回到原位。
    var entered = true
}

struct LedgerSlot: Equatable {
    let stage: LedgerStage
    let page: LedgerPage

    @MainActor var layer: LedgerLayer {
        LedgerLayer(page: page, from: stage.pages.previous, to: stage.pages.current, start: stage.pages.start)
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.stage === rhs.stage && lhs.page == rhs.page }
}

extension EnvironmentValues {
    @Entry var ledgerSlot: LedgerSlot?
}

/// 起止切页时钟。单独成一个视图，开始和结束都不刷新整个主界面。
struct PagePlaybackClock: View {
    let stage: LedgerStage
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Color.clear.accessibilityHidden(true).task(id: stage.pages.start) {
            guard let start = stage.pages.start, !Task.isCancelled else { return }
            start.begin(at: .now)
            do { try await Task.sleep(for: .milliseconds(reduced ? 120 : 590)) } catch { return }
            if stage.pages.start == start { stage.pages.start = nil }
        }
    }
}

/// 常驻页面的显隐和点按，只有它随切页刷新，页面内容不动。
struct LedgerSlotVisibility: ViewModifier {
    let slot: LedgerSlot

    func body(content: Content) -> some View {
        let layer = slot.layer
        content.opacity(layer.visible ? 1 : 0)
            .animation(nil, value: layer.visible)
            .allowsHitTesting(layer.active).accessibilityHidden(!layer.active)
            .zIndex(layer.active ? 1 : 0)
    }
}

/// 页面换到前台或退到后台时通知一次，让页面本身不必读切页状态。
struct LedgerLayerChange: ViewModifier {
    let action: (Bool) -> Void
    @Environment(\.ledgerSlot) private var slot

    func body(content: Content) -> some View {
        content.onChange(of: slot?.layer.active ?? true) { _, active in action(active) }
    }
}

// 胶囊立即跟随每次点按。若上一页还没显现，先保留当前画面，合并此间的中间目标。
// 70 ms 延迟 + 约 90 ms 到达 45% 关键帧，留一帧余量；回点原页可以直接反向。
struct PageHandoff {
    private(set) var previous: LedgerPage = .stock
    private(set) var current: LedgerPage = .stock
    private(set) var ready = ContinuousClock.now
    var start: PagePlayback?

    init(initial: LedgerPage = .stock) { current = initial; previous = initial }

    mutating func request(_ target: LedgerPage, now: ContinuousClock.Instant, reduced: Bool) {
        guard target != current else { return }
        guard reduced || target == previous || now >= ready else { return }
        start = target == previous && now < ready ? nil : PagePlayback()
        previous = current
        current = target
        ready = now.advanced(by: .milliseconds(reduced ? 0 : 180))
    }
}
