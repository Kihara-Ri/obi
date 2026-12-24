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
            ShelfCardStrip(entries: entries, tile: tile)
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

// 一个月可能有上百张。先建两屏，横向滑近末尾再补，切换视图时不必一次建完。
private struct ShelfCardStrip<Tile: View>: View {
    let entries: [ShelfEntry]
    let tile: (ShelfEntry) -> Tile
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var limit = 6

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(entries.prefix(limit)) { entry in
                    tile(entry).containerRelativeFrame(.horizontal) { width, _ in
                        typeSize.isAccessibilitySize ? min(width, 260) : width > 468 ? 152 : max(1, (width - 24) / 2.15)
                    }
                }
            }.fixedSize(horizontal: false, vertical: true).scrollTargetLayout()
        }
        .scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned)
        // 用离末尾的张数作比较值，补完仍不够时会接着补。
        .onScrollGeometryChange(for: Int.self) { area in
            let page = max(1, area.containerSize.width)
            return Int((area.contentOffset.x + page * 2 - area.contentSize.width) / page * 4)
        } action: { _, short in
            if short > 0, limit < entries.count { limit += 6 }
        }
        .ledgerAnimation(value: typeSize).ledgerAnimation(value: entries)
        .shelfInset(14)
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
