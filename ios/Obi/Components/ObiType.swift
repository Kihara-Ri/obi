// 以网页 402px 手机布局的计算字号为默认值。用户调大文字后按系统比例放大。
// 全应用只用这一套：标题 page，正文 body，说明 control，标签 caption，附注 detail。不用 .headline 等系统字号，见 D-072。
import SwiftUI

enum ObiType: CGFloat, CaseIterable {
    case tag = 10.5, detail = 11, metadata = 11.5, caption = 12
    case filter = 12.5, control = 13, album = 13.5, body = 14
    case row = 15, input = 16, page = 17, amount = 22, profit = 32
}

private struct WebText: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    func body(content: Content) -> some View {
        content.font(.system(size: size * scale, weight: weight))
    }
}

extension View {
    func obiType(_ role: ObiType, _ weight: Font.Weight = .regular) -> some View {
        webSize(role.rawValue, weight)
    }

    func webSize(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View {
        modifier(WebText(size: size, weight: weight))
    }
}

/// 列表分组标题。系统默认样式偏大，且不跟随外层字号。
struct ObiSectionTitle: View {
    let text: String
    var body: some View {
        Text(text).obiSectionTitle()
    }
}

extension Section where Parent == ObiSectionTitle, Content: View, Footer == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) {
        self.init(content: content) { ObiSectionTitle(text: title) }
    }
}

/// 系统日期胶囊固定用 17 号字。降三档后默认为 14，调大文字时仍随之放大。
private struct CompactPicker: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size

    func body(content: Content) -> some View {
        let all = DynamicTypeSize.allCases
        let index = all.firstIndex(of: size) ?? 0
        content.dynamicTypeSize(all[max(0, index - 3)])
    }
}

extension View {
    func obiCompactPicker() -> some View { modifier(CompactPicker()) }

    func obiSectionTitle() -> some View {
        obiType(.body, .semibold).foregroundStyle(ObiInk.text).textCase(nil)
    }

    /// 下拉选项的当前值同样固定用 17 号字，标题另放一侧以免一起被缩小。
    func obiMenuRow(_ title: String) -> some View {
        LabeledContent {
            pickerStyle(.menu).labelsHidden().tint(ObiInk.muted).obiCompactPicker()
        } label: { Text(title).accessibilityHidden(true) }
    }
}
