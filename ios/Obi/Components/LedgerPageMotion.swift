// 复刻 core/page-transition-play.ts 的 playTab。页面内容与顶栏分别运动，底栏在这两层之外。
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

extension EnvironmentValues {
    @Entry var ledgerLayer = LedgerLayer.stationary
}

struct PagePose: Equatable {
    let x: CGFloat
    let scale: CGFloat
    let opacity: CGFloat

    static func sample(entering: Bool, progress: CGFloat) -> Self {
        let start = entering ? Self(x: 0.26, scale: 0.88, opacity: 0) : Self(x: 0, scale: 1, opacity: 1)
        let middle = entering ? Self(x: 0.08, scale: 0.94, opacity: 1) : Self(x: 0.16, scale: 0.88, opacity: 0.55)
        let end = entering ? Self(x: 0, scale: 1, opacity: 1) : Self(x: 0.22, scale: 0.86, opacity: 0)
        let split: CGFloat = entering ? 0.45 : 0.7
        let p = min(1, max(0, progress))
        let (a, b) = p < split ? (start, middle) : (middle, end)
        let t = p < split ? p / split : (p - split) / (1 - split)
        return Self(x: a.x + (b.x - a.x) * t, scale: a.scale + (b.scale - a.scale) * t,
                    opacity: a.opacity + (b.opacity - a.opacity) * t)
    }
}

extension PagePose {
    // 两层使用同一时间原点。打断后不再各自继承上一次尚未完成的透明度。
    static func at(_ ms: Double, entering: Bool, header: Bool, reduced: Bool) -> Self {
        if header || reduced {
            let delay = reduced || !entering ? 0.0 : 80.0
            let duration = reduced ? 120.0 : (entering ? 220.0 : 160.0)
            let fraction = min(1, max(0, (ms - delay) / duration))
            let t = reduced ? fraction : UnitCurve.easeOut.value(at: fraction)
            return Self(x: 0, scale: 1, opacity: entering ? t : 1 - t)
        }
        let fraction = entering ? (ms - 70) / 520 : ms / 460
        let curve = UnitCurve.bezier(startControlPoint: UnitPoint(x: entering ? 0.2 : 0.45, y: entering ? 0.8 : 0),
                                     endControlPoint: UnitPoint(x: 0.2, y: 1))
        return sample(entering: entering, progress: curve.value(at: min(1, max(0, fraction))))
    }
}

private struct PageLayerMotion: ViewModifier {
    let header: Bool
    @Environment(\.ledgerLayer) private var layer
    @Environment(\.accessibilityReduceMotion) private var reduced

    func body(content: Content) -> some View {
        TimelineView(.animation(paused: layer.start == nil || !layer.visible)) { tick in
            let elapsed = layer.start.map { $0.elapsed(at: tick.date) } ?? 600
            let pose = PagePose.at(elapsed, entering: layer.active, header: header, reduced: reduced)
            let shift = pose.x * layer.side
            content
                .clipShape(RoundedRectangle(cornerRadius: !header && !reduced && !layer.active ? 22 : 0))
                .visualEffect { view, geometry in
                    view.scaleEffect(pose.scale, anchor: UnitPoint(x: 0.5, y: 0.45))
                        .offset(x: geometry.size.width * shift)
                }
                .opacity(pose.opacity)
        }
    }
}

extension View {
    @ViewBuilder func ledgerPageMotion(header: Bool = false, enabled: Bool = true) -> some View {
        if enabled { modifier(PageLayerMotion(header: header)) } else { self }
    }
}

// useNavTuck.ts 的横屏阈值。仅主滚动视图报告有效位移，不让小抖动使底栏闪烁。
struct DockScroll: Equatable {
    var last: CGFloat = 0
    var tucked = false

    mutating func observe(_ y: CGFloat) {
        if y < 80 {
            last = y
            tucked = false
        } else if abs(y - last) >= 8 {
            tucked = y > last
            last = y
        }
    }
}

struct DockScrollReader: ViewModifier {
    @Binding var tucked: Bool
    let active: Bool
    @State private var scroll = DockScroll()
    @Environment(\.verticalSizeClass) private var size

    func body(content: Content) -> some View {
        let compact = size == .compact
        return content.onScrollGeometryChange(for: CGFloat.self) { geometry in
            compact ? geometry.contentOffset.y + geometry.contentInsets.top : 0
        } action: { _, y in
            guard active else { return }
            scroll.observe(y)
            if tucked != scroll.tucked { tucked = scroll.tucked }
        }
        .onChange(of: size) { scroll = DockScroll(); tucked = false }
        .onChange(of: active) { scroll = DockScroll() }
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
