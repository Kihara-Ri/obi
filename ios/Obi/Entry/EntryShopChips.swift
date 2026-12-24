// 购买渠道的标签样式和两排横滑，对照 web/src/components/ShopLines.tsx 与 ShopField.css。
import ObiEntry
import SwiftUI

enum ShopChip: Identifiable, Equatable {
    case brand(ShopGroup), shop(Shop, String), add(String)

    var id: String {
        switch self {
        case .brand(let group): group.id
        case .shop(let shop, _): normShop(shop.name)
        case .add: "+"
        }
    }
    var label: String {
        switch self {
        case .brand(let group): group.label
        case .shop(_, let label), .add(let label): label
        }
    }
    fileprivate var chain: Bool { if case .brand(let group) = self { group.shops.count > 1 } else { false } }
    fileprivate var width: Double {
        if case .brand = self { shopChipWidth(label, extra: chain ? 43 : 22) } else { shopChipWidth(label) }
    }
}

/// 连锁品牌固定在下排，点开后标签才能接上分店面板。
struct ShopLines<Content: View>: View {
    let items: [ShopChip]
    /// 下排到面板之间的距离，由标签的延伸部分填满。
    var gap: CGFloat = 0
    /// 横滑内容伸到外框边缘。
    var inset: CGFloat = 14
    let focus: String?
    @ViewBuilder let content: (ShopChip) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let lines = splitShopLines(items, width: \.width, bottom: \.chain)
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 6) {
                    if !lines.top.isEmpty { line(lines.top) }
                    line(lines.bottom)
                }
                .padding(.bottom, gap)
            }
            .scrollIndicators(.hidden).contentMargins(.horizontal, inset, for: .scrollContent)
            .padding(.horizontal, -inset)
            .onAppear { if let focus { proxy.scrollTo(focus) } }
            .onChange(of: focus) { _, id in
                if let id { withAnimation(reduced ? nil : LedgerMotion.slide) { proxy.scrollTo(id) } }
            }
        }
    }

    private func line(_ items: [ShopChip]) -> some View {
        HStack(spacing: 6) { ForEach(items) { content($0).id($0.id).entryTransition() } }
    }
}

struct ShopChipStyle: ButtonStyle {
    enum Kind: Equatable { case plain, branch, on, holds, tab, quiet(Bool) }
    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        let tab = kind == .tab
        let shape = UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: tab ? 0 : 16,
                                           bottomTrailingRadius: tab ? 0 : 16, topTrailingRadius: 16)
        configuration.label.obiType(.filter, kind == .on || tab ? .semibold : .medium).lineLimit(1).fixedSize()
            .foregroundStyle(kind == .on ? ObiInk.black : kind == .quiet(false) ? ObiInk.muted : ObiInk.text)
            .padding(.horizontal, 10).frame(minHeight: 32)
            .background {
                shape.fill(kind == .on ? ObiInk.yellow : tab ? ObiInk.surface3 : quiet ? .clear : ObiInk.panel)
                    // 打开的品牌向下延伸，和分店面板连成一体。
                    .overlay(alignment: .bottom) { Rectangle().fill(ObiInk.surface3).frame(height: tab ? 7 : 0).offset(y: tab ? 6 : 0) }
            }
            .overlay { shape.strokeBorder(border, style: StrokeStyle(lineWidth: 1, dash: kind == .quiet(false) ? [3, 3] : [])) }
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.72 : 1)
            .ledgerAnimation(value: kind)
    }

    private var quiet: Bool { if case .quiet = kind { true } else { false } }
    private var border: Color {
        switch kind {
        case .plain: ObiInk.line
        case .branch, .tab: .clear
        case .on: ObiInk.yellow
        case .holds: ObiInk.link
        case .quiet: ObiInk.strongLine
        }
    }
}
