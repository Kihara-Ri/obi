// 把一组列表行画成一张卡片，圆角、描边和边距与 obiPanel 的卡片相同。系统分组列表的圆角改不了，放在一起会显得窄。
// 用在 .listStyle(.plain) 的列表里：整组加 obiCardRows()，第一行标 .top 或在前面放 ObiCardEdge(.top)，最后放 ObiCardEdge(.bottom)。
import SwiftUI

enum ObiCardPart {
    case top, middle, bottom, whole
}

extension View {
    func obiCardRows() -> some View {
        listRowBackground(ObiCardFill(part: .middle)).listRowSeparatorTint(ObiInk.line).listRowInsets(.horizontal, 30)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            .alignmentGuide(.listRowSeparatorTrailing) { $0[.trailing] }
    }

    /// 单独一行就是一张卡片，或明确是卡片第一行时用。
    func obiCardRow(_ part: ObiCardPart) -> some View {
        listRowBackground(ObiCardFill(part: part)).listRowSeparator(.hidden, edges: part == .whole ? .all : .top)
    }
}

/// 卡片的上沿或下沿。最后一行会随数据变，单独画下沿就不用知道谁在最后。
struct ObiCardEdge: View {
    let part: ObiCardPart
    init(_ part: ObiCardPart) { self.part = part }

    var body: some View {
        ObiCardFill(part: part).frame(height: 14)
            .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
            .accessibilityHidden(true)
    }
}

private struct ObiCardFill: View {
    let part: ObiCardPart

    var body: some View {
        // 不该有边线的一侧把形状伸到行外再裁掉，相邻两行就接成一整张。
        let over: CGFloat = 20
        RoundedRectangle(cornerRadius: 14).fill(ObiInk.panel)
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(ObiInk.line) }
            .padding(.top, part == .top || part == .whole ? 0 : -over)
            .padding(.bottom, part == .bottom || part == .whole ? 0 : -over)
            .clipped().padding(.horizontal, 16)
    }
}
