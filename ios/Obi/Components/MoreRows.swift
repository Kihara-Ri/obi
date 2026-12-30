// 更多的分组、角标及存储提示，对照 MorePage.tsx。
import SwiftUI

struct MoreRows: View {
    let trading, ledger: Bool
    let inventory, sales, wanted, waiting: String
    let local: Bool
    @Binding var appearance: Int
    let open: (MoreDestination) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                title("工具", first: true)
                VStack(spacing: 0) {
                    link(.lookup, "查询", "magnifyingglass", "条码 · 编号 · 专辑名")
                    if ledger {
                        divider
                        link(.statistics, "账本", "book.closed", inventory).entryTransition()
                    }
                }.background(ObiInk.panel, in: RoundedRectangle(cornerRadius: 14))
                if trading {
                    title("记录").entryTransition()
                    VStack(spacing: 0) {
                        link(.history, "交易记录", .web(.swap), sales)
                        divider
                        link(.wanted, "想要", "heart", wanted)
                        divider
                        link(.reserve, "委托", "bookmark", waiting)
                    }.background(ObiInk.panel, in: RoundedRectangle(cornerRadius: 14)).entryTransition()
                }
                title("管理")
                VStack(spacing: 0) {
                    link(.settings, "设置与备份", "gearshape")
                    divider
                    HStack(spacing: 14) {
                        icon("circle.lefthalf.filled")
                        Text("外观")
                        Spacer()
                        ObiSegments(values: [1, 2, 0], selection: $appearance, height: 32) { mode in
                            Image(systemName: mode == 1 ? "sun.max" : mode == 2 ? "moon" : "desktopcomputer")
                                .accessibilityLabel(mode == 1 ? "浅色" : mode == 2 ? "深色" : "跟随系统")
                        }.frame(width: 128)
                    }.padding(.horizontal, 14).frame(minHeight: 56)
                }.background(ObiInk.panel, in: RoundedRectangle(cornerRadius: 14))
                HStack {
                    Circle().fill(ObiInk.green).frame(width: 7, height: 7).shadow(color: ObiInk.green, radius: 4)
                    Text(local ? "数据只保存在这台设备上" : "数据保存在你的服务器")
                }.obiType(.detail).foregroundStyle(ObiInk.faint).padding(.top, 16).padding(.leading, 4)
            }
            .obiType(.row, .medium).foregroundStyle(ObiInk.text)
            .padding(.horizontal, 16).ledgerAnimation(value: trading).ledgerAnimation(value: ledger)
        }
    }

    private func title(_ text: String, first: Bool = false) -> some View {
        Text(text).obiType(.caption, .medium).frame(minHeight: 19).foregroundStyle(ObiInk.muted)
            .padding(.leading, 4).padding(.top, first ? 0 : 12).accessibilityAddTraits(.isHeader)
    }

    private var divider: some View { ObiInk.line.frame(height: 1) }

    private func icon(_ glyph: ObiGlyph) -> some View {
        ObiIcon(glyph, 20).frame(width: 30, height: 30)
            .background(ObiInk.track, in: RoundedRectangle(cornerRadius: 9))
    }

    private func link(_ id: MoreDestination, _ name: String, _ symbol: ObiGlyph, _ detail: String = "") -> some View {
        Button { open(id) } label: {
            HStack(spacing: 14) {
                icon(symbol)
                Text(name)
                Spacer()
                Text(detail).obiType(.control, .medium).foregroundStyle(ObiInk.muted)
                Image(systemName: "chevron.right").obiType(.detail).foregroundStyle(ObiInk.muted)
            }
            .padding(.horizontal, 14).frame(minHeight: 56).contentShape(Rectangle())
        }.buttonStyle(.plain).ledgerAnimation(value: detail)
    }
}

