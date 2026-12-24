// 全应用列表和表单的统一行距：系统默认行高约 49，按网页手机版收到 40 左右，点按高度不低于 40。
// 自己写了 listRowInsets 的行不受影响。新页面用这两个，不直接用 List 和 Form。
import SwiftUI

struct ObiList<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        List { Group(content: content).listRowInsets(.vertical, 9) }.modifier(DenseRows())
    }
}

struct ObiForm<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        Form { Group(content: content).listRowInsets(.vertical, 9) }.modifier(DenseRows())
    }
}

extension View {
    /// 页面上的卡片行：底色、分隔线和左右边距与网页卡片一致。不写就是系统的灰底和 20 的边距。
    func obiCardRows() -> some View {
        listRowBackground(ObiInk.panel).listRowSeparatorTint(ObiInk.line).listRowInsets(.horizontal, 14)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            .alignmentGuide(.listRowSeparatorTrailing) { $0[.trailing] }
    }
}

private struct DenseRows: ViewModifier {
    func body(content: Content) -> some View {
        content.environment(\.defaultMinListRowHeight, 40).environment(\.defaultMinListHeaderHeight, 30)
            .listSectionSpacing(14)
    }
}
