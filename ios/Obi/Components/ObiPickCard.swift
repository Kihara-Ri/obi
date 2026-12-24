// 整行可点的单选卡片，右侧圆圈随选中变实心绿勾。对照 web/src/pages/ReservationsPage.css 的 .reserve-pick。
import SwiftUI

struct ObiPickCard<Content: View>: View {
    let on: Bool
    let action: () -> Void
    @ViewBuilder let label: () -> Content

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                label().frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark").obiType(.control, .semibold)
                    .foregroundStyle(ObiInk.page).opacity(on ? 1 : 0)
                    .frame(width: 28, height: 28)
                    .background(ObiInk.green.opacity(on ? 1 : 0), in: Circle())
                    .overlay { Circle().strokeBorder(on ? ObiInk.green : ObiInk.strongLine, lineWidth: 1.5) }
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .overlay { RoundedRectangle(cornerRadius: WebMetric.smallRadius).strokeBorder(on ? ObiInk.green : ObiInk.line) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .ledgerAnimation(value: on)
    }
}
