// 顶部通知（对照 web/src/components/ui/Toast/Toast.tsx 与 core/notice.ts，2026-12-26 用户：撤销浮条简陋、灵动岛没用上）。
// 灵动岛机型（竖屏、安全区顶部 ≥ 51pt）：通知是从岛里长出来的黑色胶囊。第一行与岛同高，左翼「级别圆点 + 动作」，
// 右翼操作按钮（如「撤销」），对象名在岛下面一行；只占状态栏，不压页头的按钮。出现时从岛的大小弹开，消失时收回成岛，
// 收到岛的大小时和真正的岛重合，看不出断口。其他机型和横屏是顶部毛玻璃胶囊，与网页 Toast 同一样子，从顶端落下。
// 操作按钮底部一道细线随剩余时间退去；向上轻扫或点通知本身收起。减少动态效果时只淡入淡出。
import SwiftUI

/// 「动作 · 对象」拆成两段，规则同 web/src/core/notice.ts 的 splitNotice。
enum NoticeText {
    static let leadFits = 7.0

    /// 大致显示宽度，一个汉字为 1，ASCII 按 0.55。
    static func width(_ text: String) -> Double {
        text.unicodeScalars.reduce(0) { $0 + ($1.value < 128 ? 0.55 : 1) }
    }

    static func split(_ text: String) -> (lead: String, detail: String) {
        if let range = text.range(of: " · "), range.lowerBound > text.startIndex {
            let lead = String(text[..<range.lowerBound])
            if width(lead) <= leadFits { return (lead, String(text[range.upperBound...])) }
        }
        return width(text) <= leadFits ? (text, "") : ("", text)
    }
}

/// 灵动岛的位置与大小（pt）。不同机型相差 1–2pt，岛形通知盖得住就行。
enum IslandMetric {
    static let top: CGFloat = 11
    static let width: CGFloat = 126
    static let height: CGFloat = 37
    static let radius: CGFloat = 24
    /// 灵动岛机型的安全区顶部是 59 / 62，刘海机型 44–50。
    static let inset: CGFloat = 51
    static let maxWidth: CGFloat = 380
}

struct IslandNotice: View {
    enum Kind { case ok, warn, err }
    struct Action {
        let label: String
        var busy = false
        let run: () -> Void
    }

    let kind: Kind
    let text: String
    var action: Action?
    /// 操作可用到的时刻；按钮底部的细线按它退去。
    var until: Date?
    var island: Bool
    var dismiss: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Group {
            if island { islandBody } else { capsuleBody }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: dismiss)
        .gesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.height < -14 { dismiss() } })
        .accessibilityElement(children: .contain)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isStaticText)
    }

    // MARK: 灵动岛

    private var islandBody: some View {
        let parts = NoticeText.split(text)
        return GeometryReader { proxy in
            let total = min(proxy.size.width - 24, IslandMetric.maxWidth)
            let flank = (total - IslandMetric.width) / 2
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    HStack(spacing: 8) {
                        dot(side: 24)
                        if !parts.lead.isEmpty {
                            Text(parts.lead).obiType(.body, .semibold).lineLimit(1)
                        }
                    }
                    .padding(.leading, 7).frame(width: flank, alignment: .leading)
                    Spacer(minLength: IslandMetric.width)
                    Group { if let action { button(action, height: 28) } }
                        .padding(.trailing, 5).frame(width: flank, alignment: .trailing)
                }
                .frame(height: IslandMetric.height)
                if !parts.detail.isEmpty {
                    Text(parts.detail).obiType(.control, .semibold).lineLimit(2).multilineTextAlignment(.center)
                        .foregroundStyle(Color.white.opacity(0.72))
                        .padding(.horizontal, 18).padding(.bottom, 9)
                }
            }
            .foregroundStyle(Color.white)
            .frame(width: total)
            .background(Color.black, in: .rect(cornerRadius: IslandMetric.radius, style: .continuous))
            .frame(maxWidth: .infinity)
            .padding(.top, IslandMetric.top)
        }
        .frame(height: IslandMetric.top + IslandMetric.height + (parts.detail.isEmpty ? 0 : 44), alignment: .top)
    }

    // MARK: 普通胶囊（与网页 Toast 同样子）

    private var capsuleBody: some View {
        HStack(spacing: 10) {
            dot(side: 26)
            Text(text).obiType(.body, .semibold).foregroundStyle(ObiInk.text).lineLimit(2)
            if let action { button(action, height: 32).padding(.trailing, -10).padding(.leading, 4) }
        }
        .padding(.leading, 8).padding(.trailing, 18).frame(minHeight: 44)
        .obiFloating()
        .padding(.horizontal, 16)
    }

    // MARK: 零件

    private func dot(side: CGFloat) -> some View {
        Image(systemName: symbol).font(.system(size: side * 0.52, weight: .heavy))
            .foregroundStyle(island ? Color.black : ObiInk.panel)
            .frame(width: side, height: side).background(tone, in: Circle())
            .symbolEffect(.bounce, value: text)
            .accessibilityHidden(true)
    }

    private var symbol: String {
        switch kind {
        case .ok: "checkmark"
        case .warn: "exclamationmark"
        case .err: "xmark"
        }
    }

    private var tone: Color {
        switch kind {
        case .ok: ObiInk.green
        case .warn: ObiInk.warning
        case .err: ObiInk.red
        }
    }

    private func button(_ action: Action, height: CGFloat) -> some View {
        Button(action: action.run) {
            Text(action.label).obiType(.control, .semibold).foregroundStyle(ObiInk.black)
                .padding(.horizontal, 14).frame(minHeight: height)
                .background(ObiInk.yellow, in: Capsule())
                .overlay(alignment: .bottom) {
                    if let until { DrainLine(until: until).padding(.horizontal, 12).padding(.bottom, 4) }
                }
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(action.busy)
    }
}

/// 剩余时间细线：出现时按剩余秒数线性退到 0。
private struct DrainLine: View {
    let until: Date
    @State private var drained = false

    var body: some View {
        Capsule().fill(ObiInk.black.opacity(0.4)).frame(height: 2)
            .scaleEffect(x: drained ? 0 : 1, anchor: .leading)
            .onAppear {
                withAnimation(.linear(duration: max(0, until.timeIntervalSinceNow))) { drained = true }
            }
            .accessibilityHidden(true)
    }
}

/// 岛形通知的进出：progress 1 是展开的样子，0 是收回岛的大小；内容在后半段才显出来。
struct IslandMorph: ViewModifier, Animatable {
    nonisolated var progress: CGFloat
    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.mask(alignment: .top) {
            GeometryReader { proxy in
                let size = proxy.size
                let total = min(size.width - 24, IslandMetric.maxWidth)
                let height = max(IslandMetric.height, size.height - IslandMetric.top)
                let width = IslandMetric.width + (total - IslandMetric.width) * progress
                let tall = IslandMetric.height + (height - IslandMetric.height) * progress
                RoundedRectangle(cornerRadius: min(IslandMetric.radius, tall / 2), style: .continuous)
                    .frame(width: width, height: tall)
                    .frame(maxWidth: .infinity).padding(.top, IslandMetric.top)
            }
        }
        .compositingGroup()
        .opacity(progress <= 0.001 ? 0 : 1)
    }
}

extension AnyTransition {
    /// 灵动岛机型：从岛里长出、收回岛里；其他机型：从顶端落下、收回顶端（同网页 toast-in / toast-out）。
    static func notice(island: Bool, reduced: Bool) -> AnyTransition {
        if reduced { return .opacity }
        if island { return .modifier(active: IslandMorph(progress: 0), identity: IslandMorph(progress: 1)) }
        return .move(edge: .top).combined(with: .scale(scale: 0.7, anchor: .top)).combined(with: .opacity)
    }
}

extension Animation {
    /// 通知出现时带一点回弹，同网页 cubic-bezier(.3,1.25,.4,1)。
    static let notice = Animation.spring(response: 0.5, dampingFraction: 0.74)
}
