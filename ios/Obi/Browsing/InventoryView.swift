// 原生库存与多选，对照 web/src/pages/{ShelfPage,ShelfSummary,ShelfListedSeg,ShelfResults,BulkBar}.tsx。
import ObiCore
import ObiEntry
import ObiFlow
import ObiShelf
import ObiSync
import SwiftUI

struct InventoryView: View {
    let model: LedgerModel
    let covers: CoverLoader?
    let reauthorize: () async -> Void
    let showPending: () -> Void

    @AppStorage("shelfDisplay") private var display = ShelfDisplay.list
    @AppStorage("shelfMedium") private var medium = ShelfMedium.all
    @State private var shelf: ShelfGroup = .domestic
    @State private var query = ""
    @State private var filter = ShelfFilter.all
    @State private var sorts = ShelfSortPreferences()
    @State private var entry: EntrySheet?
    @State private var selection = InventorySelection()
    @State private var flow = InventoryFlowActions()
    @State private var listing = ListingActions()

    private struct EntrySheet: Identifiable {
        let id = UUID()
        let catalog: CatalogService
    }

    var body: some View {
        let modules = LedgerModules(model.snapshot)
        let groups = RecordGroups(records: model.snapshot.records)
        let overseas = modules.circulation && shelf == .overseas
        let records = overseas ? groups[.overseas] : groups.domesticShelf(circulationEnabled: modules.circulation)
        let listedScope = filter.effective(trading: modules.trading) == .listed
        let hasVinyl = ShelfMedium.hasVinyl(in: model.snapshot.records)
        let activeMedium: ShelfMedium = hasVinyl ? medium : .all
        let results = ShelfResults(records, query: query, medium: activeMedium, filter: filter,
                                   sort: sorts[listedScope], acquisition: modules.acquisition, trading: modules.trading)
        let visible = results.records
        let selectable = InventorySelection.selectableIDs(in: visible)
        let chosen = selection.visibleIDs(in: visible)
        let actions = InventoryBulkAction.available(selection: selection, results: visible,
            shelf: overseas ? .overseas : .domestic, snapshot: model.snapshot)
        let available = ListingAvailability(records: visible, snapshot: model.snapshot)
        let rows = entryRows(for: visible)
        @Bindable var flow = flow
        @Bindable var listing = listing
        List {
            if modules.circulation {
                Section { locationPicker(groups).listRowSeparator(.hidden, edges: .all) }
                    .listSectionSeparator(.hidden, edges: .all)
                    .entryTransition()
            }
            FlowQueueStatus(ledger: model, operations: displayedQueue(trading: modules.trading))
            InventoryUndoRow(ledger: model, flow: flow)
            ShelfSummaryRows(results: results, acquisition: modules.acquisition, circulation: modules.circulation,
                             overseas: overseas, filter: $filter) {
                PurchaseDraftsRow(model: model, covers: covers, reauthorize: reauthorize)
            }
            if modules.trading {
                Section { ShelfListedPicker(results: results, filter: $filter) }
                    .listSectionSeparator(.hidden, edges: .all)
                    .entryTransition()
            }
            if rows.isEmpty || (visible.isEmpty && !records.isEmpty) {
                let empty = ShelfPresentation.inventoryEmpty(
                    scopeIsEmpty: records.isEmpty, overseas: overseas, circulation: modules.circulation,
                    medium: activeMedium, searching: query.whenFilled != nil, results: results)
                ShelfEmptyRows(state: empty, icon: query.whenFilled != nil && !records.isEmpty
                               ? "magnifyingglass" : "opticaldisc", clear: clearFilters)
            }
            InventoryResultRows(sections: results.sections, rows: rows, display: display, model: model,
                                covers: covers, modules: modules, listing: listing, available: available,
                                showPending: showPending, selection: $selection)
        }
        .listSectionSpacing(.compact)
        .navigationTitle(modules.circulation ? "库存" : "我的收藏")
        .searchable(text: $query, prompt: ShelfPresentation.searchPrompt(acquisition: modules.acquisition))
        .copyDetails(model: model, covers: covers)
        .refreshable { await model.refresh() }
        .onChange(of: modules.circulation) { _, enabled in
            if !enabled {
                shelf = .domestic
                selection.exit()
                if flow.sheet?.requiresCirculation == true { flow.sheet = nil }
            }
        }
        .onChange(of: modules.trading) { _, enabled in
            if !enabled {
                filter = filter.effective(trading: false)
                listing.form = nil
                if case .listing = flow.sheet { flow.sheet = nil }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if selection.isSelecting {
                    Button("取消") { selection.exit() }
                } else if !records.isEmpty {
                    Button("选择") { selection.begin() }
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if selection.isSelecting {
                    Button(selection.allSelected(in: visible) ? "全不选" : "全选") {
                        selection.toggleAll(in: visible)
                    }
                    .disabled(selectable.isEmpty)
                } else {
                    ShelfControls(acquisition: modules.acquisition, hasVinyl: hasVinyl, medium: $medium,
                                  sort: Binding(get: { sorts[listedScope] }, set: { sorts[listedScope] = $0 }),
                                  filter: Binding(get: { results.filter }, set: { filter = $0 }))
                    ShelfDisplayButton(display: $display)
                    if model.apiClient != nil {
                        Button {
                            entry = EntrySheet(catalog: entryCatalog(ledger: model))
                        } label: { Label("添加", systemImage: "plus").labelStyle(.iconOnly) }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selection.isSelecting {
                InventoryBulkBar(ids: chosen, actions: actions, run: { action in
                    Task { await flow.run(action, ledger: model) { selection.exit() } }
                }, extra: { ids in BundleSaleButton(recordIDs: chosen.filter(ids.contains)) { selection.exit() } })
                .disabled(flow.submission.busy)
                .entryTransition()
            }
        }
        .sheet(item: $flow.sheet) { sheet in
            sheet.content(ledger: model) { selection.exit() }
        }
        .sheet(item: $listing.form) { $0.content(ledger: model) }
        .flowFeedback(flow.submission)
        .flowFeedback(listing.submission)
        .sheet(item: $entry) { item in
            AddRecordView(ledger: model, catalog: item.catalog, covers: covers, reauthorize: reauthorize) { status in
                if modules.circulation { shelf = status == "overseas" ? .overseas : .domestic }
                query = ""
            }
        }
        .ledgerAnimation(value: selection)
        .ledgerAnimation(value: shelf)
        .ledgerAnimation(value: display)
        .ledgerAnimation(value: results.filter)
        .ledgerAnimation(value: model.pending)
        .ledgerAnimation(value: model.snapshot.audit)
        .ledgerAnimation(value: rows)
        .ledgerAnimation(value: results.sections)
        .ledgerAnimation(value: modules)
    }

    private func clearFilters() {
        query = ""
        medium = .all
        filter = .all
    }

    private func locationPicker(_ groups: RecordGroups) -> some View {
        let domestic = groups.count(in: .domestic)
        let overseas = groups.count(in: .overseas)
        return Picker("库存地区", selection: $shelf) {
            Text(ShelfPresentation.location("国内", count: domestic)).tag(ShelfGroup.domestic)
            Text(ShelfPresentation.location("海外", count: overseas)).tag(ShelfGroup.overseas)
        }
        .pickerStyle(.segmented)
        .listRowBackground(Color.clear)
        .contentTransition(.opacity)
        .ledgerAnimation(value: domestic)
        .ledgerAnimation(value: overseas)
    }

    private func entryRows(for visible: [Record]) -> [InventoryEntryItem] {
        let handoffs = model.newRecordHandoffs
        let syncedIDs: Set<CopyLink> = handoffs.isEmpty ? [] : Set(model.snapshot.records.compactMap {
            $0["id"]?.stringValue.map(CopyLink.init)
        })
        let receipts = Dictionary(uniqueKeysWithValues: handoffs.map { ($0.preview.id, CopyLink($0.recordID)) })
        return InventoryEntryItem.rows(results: visible.compactMap(ShelfEntry.init),
                                       pending: model.pendingNewRecords + handoffs.map(\.preview),
                                       receipts: receipts, syncedIDs: syncedIDs)
    }

    private func displayedQueue(trading: Bool) -> [PendingOperation] {
        let queue = FlowQueuePresentation.operations(
            model.pending, paths: ["/api/bulk", "/api/shipments", "/api/shipment-update", "/api/listing/details"])
        guard !trading else { return queue }
        let listing = Set(ListingPresentation.operations(queue).map(\.id))
        return queue.filter { !listing.contains($0.id) }
    }
}
