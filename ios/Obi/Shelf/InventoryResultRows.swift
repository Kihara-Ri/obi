// 分组列表与封面网格保留库存多选和待同步交接，对照 web/src/pages/{ShelfResults,ShelfPage}.tsx。
import ObiCore
import ObiFlow
import ObiShelf
import ObiSync
import SwiftUI

struct InventoryResultRows: View {
    let overseas: Bool
    let sections: [ShelfSection]
    let rows: [InventoryEntryItem]
    let display: ShelfDisplay
    let model: LedgerModel
    let covers: CoverLoader?
    let modules: LedgerModules
    let listing: ListingActions
    let available: ListingAvailability
    let showPending: () -> Void
    let flow: InventoryFlowActions
    @Binding var selection: InventorySelection

    var body: some View {
        results.environment(\.showsShelfListingStatus, modules.trading)
            .environment(\.shelfOrder, sections.flatMap(\.records).compactMap { $0.id.map(CopyLink.init) })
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
                    sectionTitle(section)
                    Section {
                        ForEach(section.records.compactMap { record in
                            record.id.flatMap { recordsByID[CopyLink($0)] }
                        }, content: listRow)
                    }
                    .listSectionSeparator(.hidden, edges: .top)
                    .entryTransition()
                }
            }
        }
    }

    private func sectionTitle(_ section: ShelfSection) -> some View {
        ShelfGroupHeader(section: section, acquisition: modules.acquisition)
            .padding(.top, 12).padding(.bottom, display == .cards ? 10 : 8)
            .shelfInset(0).modifier(ShelfRegionMotion(overseas: overseas))
    }

    private func cardSection(_ section: ShelfSection) -> some View {
        Group {
            if section.id == .flat {
                Section { cardGrid(section) }
            } else {
                sectionTitle(section)
                Section { cardGrid(section) }
            }
        }
        .listSectionSeparator(.hidden, edges: .all)
        .entryTransition()
    }

    private func cardGrid(_ section: ShelfSection) -> some View {
        ShelfCardGrid(records: section.records, grouped: section.id != .flat) { record in
            card(record).modifier(ShelfRegionMotion(overseas: overseas))
        }
    }

    private func listRow(_ row: InventoryEntryItem) -> some View {
        Group {
            if case .record(let entry) = row.content, isSelectable(entry.record) {
                selectionRow(entry.record) {
                    ShelfAlbumRow(record: entry.record, covers: covers, lastSynced: model.lastSynced,
                                  acquisition: modules.acquisition)
                }
                .padding(.horizontal, 16).padding(.vertical, WebMetric.rowPadding)
            } else if !selection.isSelecting, case .record(let entry) = row.content,
                      let id = entry.record.id, StockSale.eligible(entry.record, trading: modules.trading) {
                let action = available[id]
                StockSwipeRow(id: id, flow: flow, hint: sections.first?.records.first?.id == id,
                              count: action == nil ? 1 : 2) {
                    entryContent(row)
                } actions: {
                    if let action {
                        ListingActionButton(action: action, record: entry.record, ledger: model,
                                            actions: listing, swipeFlow: flow)
                            .buttonStyle(StockSwipeStyle(primary: false))
                    }
                    StockSaleButton(record: entry.record, model: model, flow: flow)
                        .buttonStyle(StockSwipeStyle(primary: true))
                }
            } else {
                entryContent(row).disabled(selection.isSelecting)
                    .padding(.horizontal, 16).padding(.vertical, WebMetric.rowPadding)
            }
        }
        .modifier(ShelfRegionMotion(overseas: overseas))
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .listRowSeparatorTint(ObiInk.line)
        .entryTransition()
    }

    private func entryContent(_ row: InventoryEntryItem) -> some View {
        InventoryEntryRow(entry: row, acquisition: modules.acquisition, covers: covers,
                          lastSynced: model.lastSynced, showPending: showPending)
    }

    @ViewBuilder private func card(_ record: Record) -> some View {
        if let id = record.id {
            if isSelectable(record) {
                let selected = selection.ids.contains(id)
                Button { selection.toggle(record) } label: {
                    cardContent(record).overlay(alignment: .topTrailing) {
                        Image(systemName: selected ? "checkmark.square.fill" : "square")
                            .font(.system(size: 16)).foregroundStyle(selected ? ObiInk.yellow : .white)
                            .padding(9).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                            .padding(8).accessibilityHidden(true)
                    }
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                    .ledgerAnimation(value: selected)
            } else {
                VStack(spacing: 0) {
                    ShelfLink(copy: CopyLink(id), artist: record.artist) { cardContent(record) }
                        .navigationLinkIndicatorVisibility(.hidden)
                        .buttonStyle(.plain)
                        .disabled(selection.isSelecting)
                        .contextMenu {
                            if !selection.isSelecting {
                                StockSaleButton(record: record, model: model, flow: flow)
                                if let action = available[id] {
                                    ListingActionButton(action: action, record: record, ledger: model, actions: listing)
                                }
                            }
                        }
                    if !selection.isSelecting && StockSale.eligible(record, trading: modules.trading) {
                        StockSaleButton(record: record, model: model, flow: flow)
                            .buttonStyle(ShelfSaleStyle()).entryTransition()
                    }
                }
            }
        }
    }

    private func cardContent(_ record: Record) -> ShelfCard {
        ShelfCard(record: record, covers: covers, lastSynced: model.lastSynced,
                  acquisition: modules.acquisition, trading: modules.trading, circulation: modules.circulation)
    }

    private func isSelectable(_ record: Record) -> Bool {
        selection.isSelecting && !InventorySelection.selectableIDs(in: [record]).isEmpty
    }

    private func selectionRow<Content: View>(_ record: Record, @ViewBuilder content: @escaping () -> Content) -> some View {
        FlowSelectionRow(selected: record.id.map(selection.ids.contains) == true, inventory: true,
                         toggle: { selection.toggle(record) }, content: content)
    }
}
