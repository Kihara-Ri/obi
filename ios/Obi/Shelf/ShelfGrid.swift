// 对照 shelf.css：仅时间线和艺人分组横向滚动，平铺结果在手机上每行两张。
import ObiCore
import SwiftUI

struct ShelfCardGrid<Content: View>: View {
    let records: [Record]
    let grouped: Bool
    @ViewBuilder let card: (Record) -> Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let entries = records.compactMap(ShelfEntry.init)
        if grouped {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(entries) { entry in
                        tile(entry).containerRelativeFrame(.horizontal) { width, _ in
                            typeSize.isAccessibilitySize ? min(width, 260) : width > 468 ? 152 : max(1, (width - 24) / 2.15)
                        }
                    }
                }.fixedSize(horizontal: false, vertical: true).scrollTargetLayout()
            }
            .scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned)
            .ledgerAnimation(value: typeSize).ledgerAnimation(value: records)
            .shelfInset(14)
        } else {
            let count = typeSize.isAccessibilitySize ? 1 : 2
            let starts = stride(from: 0, to: entries.count, by: count).map { $0 }
            ForEach(starts, id: \.self) { index in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(entries[index..<min(index + count, entries.count)]) { entry in
                        tile(entry).frame(maxWidth: .infinity)
                    }
                    if count == 2 && index + 1 == entries.count {
                        Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                    }
                }.fixedSize(horizontal: false, vertical: true).shelfInset(12).entryTransition()
            }
        }
    }

    private func tile(_ entry: ShelfEntry) -> some View {
        card(entry.record).obiPanel(14).clipShape(RoundedRectangle(cornerRadius: 14)).entryTransition()
    }
}

struct ShelfSaleStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.obiType(.control, .semibold).foregroundStyle(ObiInk.black)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(ObiInk.yellow, in: RoundedRectangle(cornerRadius: 10))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1)
            .animation(reduced ? nil : LedgerMotion.press, value: configuration.isPressed)
            .padding(.horizontal, 11).padding(.bottom, 11)
    }
}
