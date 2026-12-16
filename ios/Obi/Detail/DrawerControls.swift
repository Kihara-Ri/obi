// 复刻网页抽屉的标题栏和固定底栏，颜色来自 styles/tokens.css。
import SwiftUI

enum DrawerPalette {
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 236/255, green: 216/255, blue: 74/255, alpha: 1)
            : UIColor(red: 251/255, green: 231/255, blue: 79/255, alpha: 1)
    })
    static let ink = Color(red: 30/255, green: 36/255, blue: 48/255)
    static let surface = Color(uiColor: .secondarySystemBackground)
}

struct DrawerButton: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.labelStyle(.titleOnly)
            .font(.footnote.weight(primary ? .semibold : .medium))
            .foregroundStyle(primary ? DrawerPalette.ink : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(primary && enabled ? DrawerPalette.accent : DrawerPalette.surface, in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary, lineWidth: primary ? 0 : 1) }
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
            .background(.background)
            .ledgerAnimation(value: size)
    }
}
