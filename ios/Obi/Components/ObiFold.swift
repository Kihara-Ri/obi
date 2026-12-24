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
            Button { withAnimation(reduced ? nil : LedgerMotion.layout) { open.toggle() } } label: {
                HStack(spacing: 10) {
                    label().frame(maxWidth: .infinity, alignment: .leading)
                    ObiFoldMark(open: open)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(open ? "已展开" : "已收起")
            if open { content().padding(.top, gap).entryTransition() }
        }
        .ledgerAnimation(value: open)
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
