// 复刻 core/page-transition-play.ts 的 playTab。页面内容与顶栏分别运动，底栏在这两层之外。
import SwiftUI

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

/// 先把页面铺满整屏、安全区手动补回，再做缩放和裁切。
/// 直接缩放时系统会收回安全区以外的部分，底栏后面的内容会断开，列表也跟着重排。
struct FullPage<Effect: ViewModifier>: ViewModifier {
    let effect: Effect

    func body(content: Content) -> some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            content.safeAreaPadding(insets)
                .frame(width: proxy.size.width + insets.leading + insets.trailing,
                       height: proxy.size.height + insets.top + insets.bottom)
                .modifier(effect)
                .ignoresSafeArea()
        }
    }
}

/// 开屏时的缩放放在铺满整屏的页面里做，底栏后面的内容不会断开。时长和曲线与 SplashEntrance 一致。
private struct StageEntrance: ViewModifier {
    let stage: LedgerStage?
    @Environment(\.accessibilityReduceMotion) private var reduced

    func body(content: Content) -> some View {
        let entered = stage?.entered ?? true
        content.scaleEffect(entered || reduced ? 1 : SplashEntrance.scale)
            .animation(reduced ? nil : SplashEntrance.animation, value: entered)
    }
}

private struct PageLayerMotion: ViewModifier {
    let header: Bool
    @Environment(\.ledgerSlot) private var slot
    @Environment(\.accessibilityReduceMotion) private var reduced

    func body(content: Content) -> some View {
        let layer = slot?.layer ?? .stationary
        TimelineView(.animation(paused: layer.start == nil || !layer.visible)) { tick in
            let elapsed = layer.start.map { $0.elapsed(at: tick.date) } ?? 600
            let pose = PagePose.at(elapsed, entering: layer.active, header: header, reduced: reduced)
            let shift = pose.x * layer.side
            if header {
                content.opacity(pose.opacity)
            } else {
                content
                    .modifier(StageEntrance(stage: slot?.stage))
                    .clipShape(RoundedRectangle(cornerRadius: !reduced && !layer.active ? 22 : 0))
                    .visualEffect { view, geometry in
                        view.scaleEffect(pose.scale, anchor: UnitPoint(x: 0.5, y: 0.45))
                            .offset(x: geometry.size.width * shift)
                    }
                    .opacity(pose.opacity)
            }
        }
    }
}

extension View {
    @ViewBuilder func ledgerPageMotion(header: Bool = false, enabled: Bool = true) -> some View {
        if !enabled { self }
        else if header { modifier(PageLayerMotion(header: true)) }
        else { modifier(FullPage(effect: PageLayerMotion(header: false))) }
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
    let slot: LedgerSlot
    @State private var scroll = DockScroll()
    @Environment(\.verticalSizeClass) private var size

    func body(content: Content) -> some View {
        let compact = size == .compact, active = slot.layer.active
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
