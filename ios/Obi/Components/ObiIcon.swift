// 全应用的线性图标：网页导出的 WebIcon 和 SF Symbols 用同一个画框，大小、粗细一致。选用哪边见 D-073。
// 字符串字面量表示 SF Symbol。尺寸是网页的画框边长，随系统大字号放大。菜单、滑动操作和系统弹窗仍用 systemImage。
import SwiftUI

enum ObiGlyph: Hashable, ExpressibleByStringLiteral {
    case web(WebIcon), system(String)
    init(stringLiteral value: String) { self = .system(value) }

    /// 包装示意图，kind 取自 packagingDisplay。
    static func packaging(_ kind: String) -> ObiGlyph {
        let name = kind.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
        return .web(WebIcon(rawValue: "WebPack" + name) ?? .packOther)
    }
}

struct ObiIcon: View {
    let glyph: ObiGlyph
    let size: CGFloat
    /// 图标独自表达内容时才写，其余视为装饰。
    var label: String?
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    init(_ glyph: ObiGlyph, _ size: CGFloat = 18, label: String? = nil) {
        self.glyph = glyph
        self.size = size
        self.label = label
    }

    var body: some View {
        let side = size * scale
        image(side)
            // 与同行文字的大写高度居中对齐。
            .alignmentGuide(.firstTextBaseline) { $0.height * 0.82 }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label ?? "")
            .accessibilityHidden(label == nil)
    }

    @ViewBuilder private func image(_ side: CGFloat) -> some View {
        switch glyph {
        case .web(let icon):
            Image(icon.rawValue).resizable().scaledToFit().frame(height: side)
        case .system(let name):
            // SF Symbols 的字形几乎占满字号，网页图标四周留白，按八成取字号后看起来一样大。
            Image(systemName: name).font(.system(size: side * 0.8)).frame(width: side, height: side)
        }
    }
}

extension Label where Title == Text, Icon == ObiIcon {
    init(_ title: String, icon: ObiGlyph, size: CGFloat = 18) {
        self.init { Text(title) } icon: { ObiIcon(icon, size) }
    }
}

extension Button where Label == SwiftUI.Label<Text, ObiIcon> {
    init(_ title: String, icon: ObiGlyph, size: CGFloat = 18, action: @escaping () -> Void) {
        self.init(action: action) { SwiftUI.Label(title, icon: icon, size: size) }
    }
}
