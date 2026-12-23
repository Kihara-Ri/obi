// 复刻网页抽屉的标题栏和固定底栏，颜色来自 styles/tokens.css。
import SwiftUI

enum DrawerPalette {
    static let accent = ObiInk.yellow
    static let ink = ObiInk.black
    static let surface = ObiInk.track
}

struct DrawerButton: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.labelStyle(.titleOnly)
            .obiType(.control, primary ? .semibold : .medium)
            .foregroundStyle(primary ? DrawerPalette.ink : configuration.role == .destructive ? ObiInk.red : ObiInk.text)
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(primary ? DrawerPalette.accent : DrawerPalette.surface, in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(ObiInk.strongLine, lineWidth: primary ? 0 : 1) }
            .contentShape(Rectangle())
            .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.72 : 1)
            .ledgerAnimation(value: enabled)
    }
}

struct DrawerBar<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout { content() }
            .buttonStyle(DrawerButton())
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(ObiInk.panel)
            .ledgerAnimation(value: size)
    }
}
