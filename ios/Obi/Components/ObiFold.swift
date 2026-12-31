// 行内展开与不进卡片的分区，对照 web/src/components/CopyField/CopyField.tsx 和 components/ui/Collapse。
import SwiftUI

/// 点标题在原处展开内容，右侧箭头随之转向。
struct ObiFold<Label: View, Content: View>: View {
    @Binding var open: Bool
    var gap: CGFloat = 10
    @ViewBuilder let label: () -> Label
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { ObiHaptics.tick(); withAnimation(reduced ? nil : LedgerMotion.layout) { open.toggle() } } label: {
                HStack(spacing: 10) {
                    label().frame(maxWidth: .infinity, alignment: .leading)
                    ObiFoldMark(open: open)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(open ? "已展开" : "已收起")
            ObiReveal(open: open) { content().padding(.top, gap) }
        }
        .ledgerAnimation(value: open)
    }
}

/// 列表行里的展开区。高度逐帧按数值变化，卡片顶边不动、只有下面伸缩。
/// 直接插入或移除内容时，原生列表只拿到新旧两个行高，会把整张卡重新摆位，看起来像整框在飞。
struct ObiReveal<Content: View>: View {
    let open: Bool
    /// 收起后仍保留内容（封面飞行、滚动定位要用到）。否则收完即移除。
    let keepsContent: Bool
    let content: () -> Content
    @State private var mounted: Bool
    @State private var shown: Bool
    @State private var natural: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduced

    init(open: Bool, keepsContent: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.open = open
        self.keepsContent = keepsContent
        self.content = content
        _mounted = State(initialValue: open || keepsContent)
        _shown = State(initialValue: open)
    }

    private var motion: Animation? { reduced ? nil : LedgerMotion.layout }

    var body: some View {
        // 外层常在，收起状态下也能收到 open 的变化。
        VStack(alignment: .leading, spacing: 0) {
            if mounted {
                content()
                    .geometryGroup()
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured($0) }
                    .modifier(RevealHeight(height: shown ? natural : 0))
                    .opacity(shown ? 1 : 0)
                    .allowsHitTesting(shown).accessibilityHidden(!shown)
            }
        }
        .onChange(of: open) { _, next in next ? show() : hide() }
    }

    private func measured(_ height: CGFloat) {
        // 展开后内容突然变高（资料读回来）也要过渡；内层逐帧变化的小步直接跟随。
        let jump = natural.map { abs($0 - height) > 60 } ?? false
        if shown && jump { withAnimation(motion) { natural = height } } else { natural = height }
        if open && !shown { withAnimation(motion) { shown = true } }
    }

    private func show() {
        mounted = true
        if natural != nil { withAnimation(motion) { shown = true } }
    }

    private func hide() {
        withAnimation(motion, completionCriteria: .removed) { shown = false } completion: {
            guard !shown, !keepsContent else { return }
            mounted = false
            natural = nil
        }
    }
}

private struct RevealHeight: ViewModifier, @MainActor Animatable {
    /// nil 是还没量到高度，按内容自然高度摆放。
    var height: CGFloat?
    var animatableData: CGFloat {
        get { height ?? 0 }
        set { if height != nil { height = newValue } }
    }

    func body(content: Content) -> some View {
        content.frame(height: height, alignment: .top).clipped()
    }
}

struct ObiFoldMark: View {
    let open: Bool

    var body: some View {
        Image(systemName: "chevron.down").obiType(.caption, .semibold).foregroundStyle(ObiInk.faint)
            .rotationEffect(.degrees(open ? 180 : 0)).accessibilityHidden(true)
    }
}

extension View {
    /// 分区横向铺满面板，行内自带边距。用于照片、检索这类本身带框的内容，免得被分组圆角裁角。
    func obiBareRows() -> some View {
        listRowBackground(Color.clear).listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
            .listSectionMargins(.horizontal, 0)
    }
}

extension Section where Parent == AnyView, Content: View, Footer == EmptyView {
    /// 面板里的分区标题，与没有卡片的分区左边对齐。
    init(formTitle: String, bare: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(content: content) {
            AnyView(ObiSectionTitle(text: formTitle)
                .listRowInsets(EdgeInsets(top: 4, leading: bare ? 16 : 0, bottom: 6, trailing: 0)))
        }
    }
}
