// 分组列表与封面网格保留库存多选和待同步交接，对照 web/src/pages/{ShelfResults,ShelfPage}.tsx。
import ObiCore
import ObiFlow
import ObiShelf
import ObiSync
import SwiftUI

struct InventoryResultRows: View {
    let sections: [ShelfSection]
    let rows: [InventoryEntryItem]
    let display: ShelfDisplay
    let model: LedgerModel
    let covers: CoverLoader?
    let modules: LedgerModules
    let listing: ListingActions
    let available: ListingAvailability
    let showPending: () -> Void
    @Binding var selection: InventorySelection

    var body: some View {
        results.environment(\.showsShelfListingStatus, modules.trading)
    }

    @ViewBuilder private var results: some View {
        if display == .list && sections.first?.id == .flat {
            Section { ForEach(rows, content: listRow) }
                .listSectionSeparator(.hidden, edges: .top)
                .entryTransition()
        } else {
            let recordsByID = Dictionary(rows.compactMap { row -> (CopyLink, InventoryEntryItem)? in
                if case .record(let entry) = row.content { return (entry.id, row) }
                return nil
            }, uniquingKeysWith: { first, _ in first })
            ForEach(rows.filter { if case .pending = $0.content { true } else { false } }, content: listRow)
            ForEach(sections) { section in
                if display == .cards {
                    cardSection(section)
                } else {
                    Section {
                        ForEach(section.records.compactMap { record in
                            record.id.flatMap { recordsByID[CopyLink($0)] }
                        }, content: listRow)
                    } header: {
                        ShelfGroupHeader(section: section, acquisition: modules.acquisition)
                    }
                    .listSectionSeparator(.hidden, edges: .top)
                    .entryTransition()
                }
            }
        }
    }

    private func cardSection(_ section: ShelfSection) -> some View {
        Group {
            if section.id == .flat {
                Section { cardGrid(section) }
            } else {
                Section {
                    cardGrid(section)
                } header: {
                    ShelfGroupHeader(section: section, acquisition: modules.acquisition)
                }
            }
        }
        .listSectionSeparator(.hidden, edges: .all)
        .entryTransition()
    }

    private func cardGrid(_ section: ShelfSection) -> some View {
        ShelfCardGrid(records: section.records, card: card)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden, edges: .all)
    }

    private func listRow(_ row: InventoryEntryItem) -> some View {
        Group {
            if case .record(let entry) = row.content, isSelectable(entry.record) {
                selectionRow(entry.record) {
                    CopyRow(record: entry.record, covers: covers, lastSynced: model.lastSynced,
                            amount: modules.acquisition ? entry.record.cost?.formatted(as: .cny) ?? "—" : nil,
                            amountLabel: "成本")
                }
            } else {
                InventoryEntryRow(entry: row, acquisition: modules.acquisition, covers: covers,
                                  lastSynced: model.lastSynced, showPending: showPending)
                    .disabled(selection.isSelecting)
                    .swipeActions(allowsFullSwipe: false) {
                        if !selection.isSelecting, case .record(let entry) = row.content,
                           let id = entry.record.id, let action = available[id] {
                            ListingActionButton(action: action, record: entry.record, ledger: model,
                                                actions: listing, swipe: true)
                        }
                    }
            }
        }
        .entryTransition()
    }

    @ViewBuilder private func card(_ record: Record) -> some View {
        if let id = record.id {
            if isSelectable(record) {
                selectionRow(record) { cardContent(record) }
            } else {
                NavigationLink(value: CopyLink(id)) { cardContent(record) }
                    .navigationLinkIndicatorVisibility(.hidden)
                    .buttonStyle(.plain)
                    .disabled(selection.isSelecting)
                    .contextMenu {
                        if !selection.isSelecting, let action = available[id] {
                            ListingActionButton(action: action, record: record, ledger: model, actions: listing)
                        }
                    }
            }
        }
    }

    private func cardContent(_ record: Record) -> ShelfCard {
        ShelfCard(record: record, covers: covers, lastSynced: model.lastSynced,
                  acquisition: modules.acquisition, trading: modules.trading)
    }

    private func isSelectable(_ record: Record) -> Bool {
        selection.isSelecting && !InventorySelection.selectableIDs(in: [record]).isEmpty
    }

    private func selectionRow<Content: View>(_ record: Record, @ViewBuilder content: @escaping () -> Content) -> some View {
        FlowSelectionRow(selected: record.id.map(selection.ids.contains) == true,
                         toggle: { selection.toggle(record) }, content: content)
    }
}
