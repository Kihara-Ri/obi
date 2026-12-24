// 委托专辑的「已预定 · 客户」和「定金已结 / 定金未结」标签，对照 web/src/components/ReserveTag.tsx。
// 定金状态除了颜色，还用实线和虚线区分。
import ObiReserve
import SwiftUI

struct ReserveTag: View {
    enum Style { case row, cover, pill }

    let hold: ReserveHold
    var style = Style.row

    var body: some View {
        ObiWrap(gap: 4, leading: true) {
            tag(hold.title, color: ObiInk.violet)
            tag(hold.depositTitle, color: hold.paid ? ObiInk.green : ObiInk.muted, dashed: !hold.paid)
        }
        .contentTransition(.opacity)
        .ledgerAnimation(value: hold)
    }

    private func tag(_ text: String, color: Color, dashed: Bool = false) -> some View {
        Text(text).obiType(style == .pill ? .detail : .tag, .semibold).lineLimit(1).foregroundStyle(color)
            .padding(.horizontal, style == .pill ? 9 : 7).padding(.vertical, style == .pill ? 4 : 2)
            // 封面上垫深底，浅色封面也看得清。
            .background(style == .cover ? Color.black.opacity(0.92) : style == .row ? ObiInk.surface3 : .clear, in: Capsule())
            .overlay { Capsule().strokeBorder(color, style: StrokeStyle(lineWidth: 1, dash: dashed ? [3, 2] : [])) }
            .environment(\.colorScheme, style == .cover ? .dark : scheme)
    }

    @Environment(\.colorScheme) private var scheme
}

extension EnvironmentValues {
    /// 库存各行按副本 ID 取自己的预定，交易模块关闭时为空。
    @Entry var reserveHolds: [String: ReserveHold] = [:]
}
