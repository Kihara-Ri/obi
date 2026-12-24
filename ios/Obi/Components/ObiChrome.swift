// 对照 web/src/styles/tokens.css、layout.css 的移动端表面、分段与导航。
import SwiftUI

enum ObiInk {
    static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let rgba = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(rgba >> 24) / 255, green: CGFloat(rgba >> 16 & 255) / 255,
                           blue: CGFloat(rgba >> 8 & 255) / 255, alpha: CGFloat(rgba & 255) / 255)
        })
    }
    static let scrim = pair(0x151c2dff, 0x06080cff)
    static let wood = pair(0x9a6436ff, 0x6a4022ff)
}

extension View {
    func obiBadge(_ color: Color) -> some View {
        obiType(.detail, .semibold).monospacedDigit().foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(color.opacity(0.08), in: Capsule())
            .overlay { Capsule().strokeBorder(color.opacity(0.24)) }
    }

    func obiPanel(_ radius: CGFloat = WebMetric.smallRadius, fill: Color = ObiInk.panel) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(ObiInk.line) }
    }

    func headerGlass() -> some View {
        let shape = RoundedRectangle(cornerRadius: WebMetric.actionRadius, style: .circular)
        // CSS box-shadow applies once to the box, not to each label and layer.
        return background {
            shape.fill(ObiInk.nav)
                .shadow(color: .black.opacity(WebMetric.glassOpacity), radius: WebMetric.glassRadius, y: WebMetric.glassY)
        }
        .overlay { shape.strokeBorder(ObiInk.strongLine) }
    }

    func obiFloating() -> some View {
        background(.regularMaterial, in: Capsule())
            .overlay { Capsule().strokeBorder(ObiInk.muted.opacity(0.26)) }
            .shadow(color: .black.opacity(0.17), radius: 9, y: 5)
    }

    func shelfInset(_ bottom: CGFloat = 8) -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: bottom, trailing: 16))
            .listRowSeparator(.hidden).listRowBackground(Color.clear)
    }

    func obiTitle(_ title: String) -> some View {
        navigationTitle(title).toolbar(.hidden, for: .navigationBar)
            .scrollContentBackground(.hidden).background(ObiInk.page)
            .ledgerPageMotion()
            .safeAreaInset(edge: .top, spacing: 0) {
                ObiPageTitle(title: title)
            }
    }
}

struct ObiSegments<Value: Hashable, Content: View>: View {
    let values: [Value]
    @Binding var selection: Value
    var location = false
    var height: CGFloat = WebMetric.segmentHeight
    var enabled: (Value) -> Bool = { _ in true }
    @ViewBuilder let label: (Value) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let gap: CGFloat = location ? 0 : 3
        HStack(spacing: gap) {
            ForEach(values, id: \.self) { value in
                let active = selection == value
                Button {
                    ObiHaptics.selection(from: selection, to: value)
                    selection = value
                } label: {
                    label(value).webSize(location ? WebMetric.actionSize : WebMetric.segmentText, active ? .semibold : .medium)
                        .foregroundStyle(active ? ObiInk.text : ObiInk.muted)
                        .frame(maxWidth: .infinity, minHeight: height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(!enabled(value)).opacity(enabled(value) ? 1 : 0.46)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .background {
            GeometryReader { proxy in
                let step = (proxy.size.width + gap) / CGFloat(max(values.count, 1))
                RoundedRectangle(cornerRadius: location ? 9 : 8).fill(ObiInk.thumb)
                    .overlay { RoundedRectangle(cornerRadius: location ? 9 : 8).strokeBorder(ObiInk.hairline) }
                    .shadow(color: ObiInk.shadowInk, radius: 3, y: 2)
                    .frame(width: max(0, step - gap))
                    .offset(x: step * CGFloat(values.firstIndex(of: selection) ?? 0))
                    // 还没选时不显示滑块，免得像已选第一项。
                    .opacity(values.contains(selection) ? 1 : 0)
            }
        }
        .padding(location ? 3 : 4)
        .background(ObiInk.track, in: RoundedRectangle(cornerRadius: location ? 12 : 10))
        .overlay { if !location { RoundedRectangle(cornerRadius: 10).strokeBorder(ObiInk.line) } }
        .animation(reduced ? nil : LedgerMotion.slide, value: selection)
    }
}

struct ObiPageTitle: View {
    let title: String

    var body: some View {
        Text(title).obiType(.page, .semibold).foregroundStyle(ObiInk.text)
            .frame(maxWidth: .infinity, minHeight: 64).padding(.bottom, 6)
            .background(ObiInk.page).ledgerPageMotion(header: true)
    }
}

struct ObiActionStyle: ButtonStyle {
    let primary: Bool
    var quiet = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.obiType(.control, primary ? .semibold : .medium).fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(primary ? ObiInk.black : quiet ? ObiInk.muted : ObiInk.text)
            .padding(.horizontal, quiet ? 8 : 16).frame(minHeight: 42)
            .background {
                if !quiet { Color.clear.obiPanel(10, fill: primary ? ObiInk.yellow : ObiInk.track) }
            }.contentShape(Rectangle())
            .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1)
            .animation(reduced ? nil : LedgerMotion.press, value: configuration.isPressed)
            .ledgerAnimation(value: enabled)
    }
}
