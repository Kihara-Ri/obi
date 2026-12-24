// 分组列表与封面网格保留库存多选和待同步交接，对照 web/src/pages/{ShelfResults,ShelfPage}.tsx。
import ObiCore
import ObiFlow
import ObiShelf
import SwiftUI

struct InventoryResultRows: View {
    let page: ShelfPageData
    let rows: [InventoryEntryItem]
    let display: ShelfDisplay
    let shelf: ShelfRowContext

    var body: some View {
        results.environment(\.showsShelfListingStatus, shelf.modules.trading)
            .environment(\.reserveHolds, page.holds)
            .environment(\.shelfOrder, page.order)
    }

    @ViewBuilder private var results: some View {
        let sections = page.results.sections
        if display == .list && sections.first?.id == .flat {
            Section { list(rows) }
                .listSectionSeparator(.hidden, edges: .top)
                .entryTransition()
        } else {
            let recordsByID = Dictionary(rows.compactMap { row -> (CopyLink, InventoryEntryItem)? in
                if case .record(let entry) = row.content { return (entry.id, row) }
                return nil
            }, uniquingKeysWith: { first, _ in first })
            list(rows.filter { if case .pending = $0.content { true } else { false } })
            ForEach(sections) { section in
                if display == .cards {
                    cardSection(section)
                } else {
                    sectionTitle(section)
                    Section {
                        list(section.records.compactMap { record in
                            record.id.flatMap { recordsByID[CopyLink($0)] }
                        })
                    }
                    .listSectionSeparator(.hidden, edges: .top)
                    .entryTransition()
                }
            }
        }
    }

    private func list(_ entries: [InventoryEntryItem]) -> some View {
        let first = page.results.sections.first?.records.first?.id
        let items = entries.map { entry in
            let id = entry.record?.id
            return ShelfRowItem(entry: entry, action: id.flatMap { page.available[$0] }, hint: id != nil && id == first)
        }
        // 只捕获共用对象。闭包若带上 self，系统会逐行比较整本账。
        return ForEach(items) { [shelf] item in ShelfRecordRow(item: item, shelf: shelf).entryTransition() }
    }

    private func sectionTitle(_ section: ShelfSection) -> some View {
        ShelfGroupHeader(section: section, acquisition: shelf.modules.acquisition)
            .padding(.top, 12).padding(.bottom, display == .cards ? 10 : 8)
            .shelfInset(0).modifier(ShelfRegionMotion(overseas: shelf.overseas))
    }

    private func cardSection(_ section: ShelfSection) -> some View {
        Group {
            if section.id != .flat { sectionTitle(section) }
            Section {
                ShelfCardGrid(records: section.records, grouped: section.id != .flat) { [shelf, available = page.available] record in
                    ShelfRecordCard(record: record, action: record.id.flatMap { available[$0] }, shelf: shelf)
                }
            }
        }
        .listSectionSeparator(.hidden, edges: .all)
        .entryTransition()
    }
}
