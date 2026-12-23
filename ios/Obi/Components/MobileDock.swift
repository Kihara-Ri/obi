// 对照 AppNav.tsx、navIcons.tsx、layout.css。单个常驻滑块与按钮共用同一组列宽。
import SwiftUI

enum LedgerPage: Int, Hashable { case gallery = -1, stock, transit, trade, more }

struct DockGeometry {
    let unit: CGFloat
    let selected: Int

    init(width: CGFloat, count: Int, selected: Int) {
        unit = max(0, width - 2 * (WebMetric.dockInset + 1)) / (CGFloat(count) + 1.3)
        self.selected = selected
    }

    var pillWidth: CGFloat { unit * 2.3 }
    func width(_ index: Int) -> CGFloat { index == selected ? pillWidth : unit }
    func start(_ index: Int) -> CGFloat { CGFloat(index) * unit + (index > selected ? unit * 1.3 : 0) }
}

extension EnvironmentValues {
    @Entry var orderArrivals: [LedgerPage: UUID] = [:]
}

struct MobileDock: View {
    @Environment(\.orderArrivals) private var arrivals
    struct Item: Identifiable {
        let id: LedgerPage
        let label: String
        let count: Int
    }

    let items: [Item]
    let selection: LedgerPage
    let select: (LedgerPage) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        GeometryReader { proxy in
            let active = items.firstIndex { $0.id == selection } ?? 0
            let grid = DockGeometry(width: proxy.size.width, count: items.count, selected: active)
            ZStack(alignment: .leading) {
                Capsule().fill(ObiInk.yellow)
                    .shadow(color: ObiInk.glow, radius: WebMetric.pillRadius, y: WebMetric.pillY)
                    .frame(width: grid.pillWidth, height: WebMetric.dockItem)
                    .offset(x: grid.start(active)).allowsHitTesting(false)
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    button(item, width: grid.width(index), active: index == active)
                        .keyframeAnimator(initialValue: CGFloat(1), trigger: arrivals[item.id]) { [reduced] button, scale in
                            button.scaleEffect(reduced ? 1 : scale)
                        } keyframes: { _ in
                            CubicKeyframe(1.16, duration: 0.16)
                            CubicKeyframe(1, duration: 0.16)
                        }
                        .orderPosition(dock: item.id)
                        .offset(x: grid.start(index))
                }
            }
            .padding(WebMetric.dockInset + 1)
            .animation(reduced ? nil : LedgerMotion.slide, value: active)
            .animation(reduced ? nil : LedgerMotion.slide, value: items.map(\.id))
        }
        .obiDockSurface()
    }

    private func button(_ item: Item, width: CGFloat, active: Bool) -> some View {
        let badge = item.count > 0
        return Button { select(item.id) } label: {
            HStack(spacing: 0) {
                // 底栏字号固定，图标也不随大字号放大。
                Image(decorative: item.id.dockIcon.rawValue).resizable().frame(width: 22, height: 22)
                Text(item.label).font(.system(size: WebMetric.dockText, weight: .semibold))
                    .fixedSize()
                    .opacity(active ? 1 : 0)
                    .animation(reduced ? nil : .timingCurve(0.25, 0.1, 0.25, 1, duration: 0.18).delay(active ? 0.1 : 0), value: active)
                    .padding(.leading, 6)
                    .frame(width: active ? CGFloat(item.label.count) * 14 + 6 : 0, alignment: .leading)
                    .clipped()
            }
            .foregroundStyle(active ? ObiInk.black : ObiInk.muted)
            .offset(x: active && badge ? -12 : 0)
            .frame(width: width, height: WebMetric.dockItem)
            .overlay {
                if badge {
                    Text(String(item.count)).font(.system(size: WebMetric.badgeText, weight: .bold)).monospacedDigit()
                        .foregroundStyle(active ? ObiInk.yellow : ObiInk.black)
                        .frame(minWidth: 16, minHeight: 16).padding(.horizontal, 4)
                        .background(active ? ObiInk.black : ObiInk.yellow, in: Capsule())
                        .overlay { Capsule().stroke(active ? ObiInk.yellow : ObiInk.nav, lineWidth: 1.5) }
                        .animation(reduced ? nil : .easeInOut(duration: 0.2), value: active)
                        .offset(x: active ? width / 2 - 21 : 16, y: active ? 0 : -8)
                        .animation(reduced ? nil : LedgerMotion.slide, value: active)
                        .contentTransition(.numericText()).entryTransition()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(item.label)
        .accessibilityValue(badge ? String(item.count) : "")
        .accessibilityAddTraits(active ? .isSelected : [])
        .ledgerAnimation(value: item.count)
    }
}

private extension LedgerPage {
    var dockIcon: WebIcon {
        switch self {
        case .gallery: .navGallery
        case .stock: .navDomestic
        case .transit: .navTransit
        case .trade: .navShipping
        case .more: .navMore
        }
    }
}

extension View {
    func obiDockSurface() -> some View {
        self
        .frame(maxWidth: 520, minHeight: WebMetric.dockHeight, maxHeight: WebMetric.dockHeight)
        .background {
            Capsule().fill(ObiInk.nav).shadow(color: .black.opacity(0.28), radius: 14, y: 10)
        }
        .background(.thinMaterial, in: Capsule())
        .overlay { Capsule().strokeBorder(ObiInk.strongLine) }
        .padding(.horizontal, 12)
    }
}
