// 全应用列表和表单的统一行距：系统默认行高约 49，按网页手机版收到 40 左右，点按高度不低于 40。
// 自己写了 listRowInsets 的行不受影响。新页面用这两个，不直接用 List 和 Form。
import SwiftUI

struct ObiList<Content: View>: View {
    /// 画卡片上下沿的列表要传 0，否则沿也会被撑到 40。
    var minRow: CGFloat = 40
    @ViewBuilder let content: () -> Content

    var body: some View {
        List { Group(content: content).listRowInsets(.vertical, 9) }.modifier(DenseRows(minRow: minRow))
    }
}

struct ObiForm<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        Form { Group(content: content).listRowInsets(.vertical, 9) }.modifier(DenseRows())
    }
}

private struct DenseRows: ViewModifier {
    var minRow: CGFloat = 40
    func body(content: Content) -> some View {
        content.environment(\.defaultMinListRowHeight, minRow).environment(\.defaultMinListHeaderHeight, 30)
            .listSectionSpacing(14)
    }
}
