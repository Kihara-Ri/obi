// 以网页 402px 手机布局的计算字号为默认值。用户调大文字后按系统比例放大。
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
