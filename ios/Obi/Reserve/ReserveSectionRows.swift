// 一次委托的清单按状态分段（2026-12-31 用户定案），对照 web/src/forms/ReserveSections.tsx：
// 待找展开排最前，已找到、已交付各收成一行（张数、一句话、封面叠）。待找清空时已找到自动展开，
// 整次交付完的已交付直接展开；展开过的段不因张数变化自己合上。
import ObiCore
import ObiReserve
import SwiftUI

struct ReserveSectionRows<Row: View>: View {
    let items: [ReserveItem]
    let records: [Record]
    let covers: CoverLoader?
    let lastSynced: Date?
    let showsProfit: Bool
    @ViewBuilder let row: (ReserveItem, Bool) -> Row

    @State private var foundChoice: Bool?
    @State private var deliveredChoice: Bool?

    var body: some View {
        let sections = ReserveSections(items, records: records)
        if !sections.wanted.isEmpty {
            Text("待找 \(sections.wanted.count)")
                .obiType(.body, .bold).monospacedDigit().foregroundStyle(ObiInk.text)
                .contentTransition(.numericText())
                .listRowSeparator(.visible, edges: .top).listRowSeparator(.hidden, edges: .bottom)
                .accessibilityAddTraits(.isHeader).entryTransition()
            ReserveGroupedRows(items: sections.wanted, row: row)
        }
        fold("已找到", note: sections.foundNote, items: sections.found,
             auto: sections.wanted.isEmpty, choice: $foundChoice)
        fold("已交付", note: showsProfit ? "展开看定金和毛利" : "展开看定金", items: sections.delivered,
             auto: sections.wanted.isEmpty && sections.found.isEmpty, choice: $deliveredChoice)
    }

    @ViewBuilder private func fold(_ title: String, note: String, items: [ReserveItem], auto: Bool,
                                   choice: Binding<Bool?>) -> some View {
        if !items.isEmpty {
            let open = choice.wrappedValue ?? auto
            Button {
                ObiHaptics.tick()
                withAnimation(reduceMotion ? nil : .default) { choice.wrappedValue = !open }
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(title) \(items.count)").obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                            .monospacedDigit().contentTransition(.numericText())
                        if !note.isEmpty {
                            Text(note).obiType(.caption).foregroundStyle(ObiInk.muted).entryTransition()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    stack(Array(items.prefix(4)))
                    Image(systemName: "chevron.right").obiType(.control, .semibold).foregroundStyle(ObiInk.faint)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "已展开" : "已收起")
            .listRowSeparator(.visible, edges: .top).listRowSeparator(.hidden, edges: .bottom)
            .onChange(of: auto, initial: true) { _, now in
                if now && choice.wrappedValue == nil { choice.wrappedValue = true }
            }
            .entryTransition()
            if open { ReserveGroupedRows(items: items, row: row) }
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func stack(_ items: [ReserveItem]) -> some View {
        HStack(spacing: -8) {
            ForEach(items) { item in
                let record = records.first { item.recordID != nil && $0.id == item.recordID }
                ArtworkView(source: record?.cover.map(ArtworkReference.cover), label: ReservePresentation.rowTitle(item),
                            loader: covers, lastSynced: lastSynced, side: 30, fillSquare: true,
                            catalogSources: item.coverSources)
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(ObiInk.panel, lineWidth: 2) }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
