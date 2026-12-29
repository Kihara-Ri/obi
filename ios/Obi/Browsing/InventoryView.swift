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
    @AppStorage("shelfOverseas") private var abroad = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var menu: ShelfMenu?
    private var shelf: ShelfGroup {
        get { abroad ? .overseas : .domestic }
        nonmutating set { abroad = newValue == .overseas }
    }
    @State private var gallery = false
    @State private var exporting = false
    @State private var query = ""
    @State private var filter = ShelfFilter.all
    @State private var sorts = ShelfSortPreferences()
    @State private var entry: EntrySheet?
    @State private var batchPurchase = false
    @Bindable var flow: InventoryFlowActions
    @AppStorage("saleChannel") private var lastChannel = "闲鱼"
    @State private var listing = ListingActions()
    @State var cache = ShelfPageCache()

    private struct EntrySheet: Identifiable {
        let id = UUID()
        let catalog: CatalogService
    }

    var body: some View {
        let tables = model.tables
        let context = InventoryContext(modules: tables.modules, shipments: tables.shipments, settings: tables.settings)
        let page = cache.page(.init(records: tables.records, context: context, overseas: abroad, query: query,
                                    medium: medium, filter: filter, sorts: sorts))
        let modules = page.modules, groups = page.groups, overseas = page.overseas, records = page.records
        let listedScope = page.listedScope, hasVinyl = page.hasVinyl, activeMedium = page.medium
        let results = page.results, visible = page.visible
        let order = Binding(get: { sorts[listedScope] }, set: { sorts[listedScope] = $0 })
        let selection = flow.selection
        let actions = InventoryBulkAction.available(selection: selection, results: records,
            shelf: overseas ? .overseas : .domestic, context: context)
        let rows = entryRows(for: visible)
        @Bindable var listing = listing
        List {
            FlowQueueStatus(ledger: model, operations: displayedQueue(trading: modules.trading))
            InventoryUndoRow(ledger: model, flow: flow)
            if modules.circulation {
                locationPicker(groups).shelfInset(14).entryTransition()
            }
            ShelfSummaryRows(results: results, acquisition: modules.acquisition, circulation: modules.circulation,
                             overseas: overseas, filter: $filter).shelfInset(12)
            PurchaseDraftsRow(model: model, covers: covers, reauthorize: reauthorize).shelfInset(12)
            ShelfSearchField(prompt: ShelfPresentation.searchPrompt(acquisition: modules.acquisition), query: $query).shelfInset()
            if modules.trading {
                ShelfListedPicker(results: results, filter: $filter).shelfInset().entryTransition()
            }
            let flat = results.sections.first?.id == .flat
            ShelfToolbar(acquisition: modules.acquisition, listed: listedScope, hasVinyl: hasVinyl,
                         menu: $menu, sort: order, medium: $medium, display: $display).shelfInset(query.whenFilled == nil && !flat ? 8 : 18)
            if let term = query.whenFilled { ShelfLookupRow(term: term).shelfInset(14).entryTransition() }
            if rows.isEmpty || (visible.isEmpty && !records.isEmpty) {
                let empty = ShelfPresentation.inventoryEmpty(
                    overseas: overseas, circulation: modules.circulation,
                    medium: activeMedium, searching: query.whenFilled != nil)
                ShelfEmptyRows(state: empty, icon: "square.split.2x1", canAdd: model.apiClient != nil, local: model.isLocal) {
                    if query.whenFilled != nil { query = "" }
                    else if activeMedium != .all { medium = .all }
                    else if model.apiClient != nil { entry = EntrySheet(catalog: entryCatalog(ledger: model)) }
                }.shelfInset()
            }
            InventoryResultRows(page: page, rows: rows, display: display, shelf: ShelfRowContext(
                model: model, covers: covers, flow: flow, listing: listing, modules: modules, overseas: overseas))
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background(ObiInk.page)
        .environment(\.defaultMinListRowHeight, 0).scrollDismissesKeyboard(.interactively)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.refresh() }
        .onChange(of: modules.circulation) { _, enabled in
            if !enabled {
                shelf = .domestic
                flow.selection.exit()
                if flow.sheet?.requiresCirculation == true { flow.sheet = nil }
            }
        }
        .onChange(of: modules.trading) { _, enabled in
            if !enabled {
                filter = filter.effective(trading: false)
                listing.form = nil
                flow.sale = nil
                if case .listing = flow.sheet { flow.sheet = nil }
            }
        }
        .modifier(ShelfFlip(display: display, covers: covers, synced: model.lastSynced))
        .modifier(ShelfOptionsLayer(acquisition: modules.acquisition, listed: listedScope, menu: $menu, sort: order, medium: $medium))
        .onChange(of: shelf) { flow.selection.exit(); flow.openSwipe = nil; menu = nil }
        .modifier(LedgerLayerChange { active in
            menu = nil
            if active { resetPage() }
        })
        .onChange(of: gallery) { resetPage() }
        .onChange(of: results.reviewCount, initial: true) { _, count in
            if count == 0 && filter == .review { filter = .all }
        }
        .ledgerPageMotion()
        .simultaneousGesture(TapGesture().onEnded { flow.openSwipe = nil }, isEnabled: flow.openSwipe != nil)
        .onScrollPhaseChange { _, phase in if phase == .interacting { flow.openSwipe = nil } }
        .onAppear { flow.showPending = showPending }
        .onDisappear { flow.openSwipe = nil }
        .onChange(of: flow.destination, initial: true) { _, target in
            guard let target else { return }
            flow.destination = nil; gallery = false
            resetPage()
            shelf = modules.circulation ? target : .domestic
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            ShelfHeader(modules: modules, gallery: $gallery, selection: $flow.selection, visible: visible,
                        count: selection.visibleIDs(in: records).count, canAdd: model.apiClient != nil, export: { exporting = true },
                        add: { entry = EntrySheet(catalog: entryCatalog(ledger: model)) }, batch: { batchPurchase = true })
        }
        .sheet(isPresented: $exporting) { StockExport(model: model, covers: covers) }
        .accessibilityHidden(gallery).allowsHitTesting(!gallery)
        .overlay {
            if gallery {
                CoverWall(model: model, covers: covers, gallery: $gallery, standalone: false).transition(.opacity)
            }
        }
        .ledgerAnimation(value: gallery)
        .onChange(of: modules) { _, next in
            if !next.showcase || next.galleryHome { gallery = false }
        }
        .onChange(of: selection.isSelecting ? actions : nil, initial: true) { _, next in
            flow.openSwipe = nil
            flow.bulkActions = next
        }
        .sheet(item: $flow.sale) { sale in
            SaleSheet(records: sale.records, ledger: model, lastChannel: lastChannel, fromBulkBar: sale.fromBulkBar,
                      delivery: sale.delivery) { if sale.fromBulkBar { flow.selection.exit() } }
        }
        .sheet(item: $flow.sheet) { sheet in
            sheet.content(ledger: model) { flow.selection.exit() }
        }
        .sheet(item: $listing.form) { $0.content(ledger: model) }
        .flowFeedback(flow.submission)
        .flowFeedback(listing.submission)
        .sheet(isPresented: $batchPurchase) {
            BatchPurchaseView(ledger: model, covers: covers, reauthorize: reauthorize) { status in
                if modules.circulation { shelf = status == "overseas" ? .overseas : .domestic }
                query = ""
            }
        }
        .sheet(item: $entry) { item in
            AddRecordView(ledger: model, catalog: item.catalog, covers: covers, reauthorize: reauthorize) { status in
                if modules.circulation { shelf = status == "overseas" ? .overseas : .domestic }
                query = ""
            }
        }
        .ledgerAnimation(value: selection)
        .ledgerAnimation(value: shelf)
        .animation(reduced ? nil : .easeOut(duration: 0.24), value: display)
        .ledgerAnimation(value: results.filter)
        .ledgerAnimation(value: model.pending)
        .ledgerAnimation(value: model.tables.audit)
        .ledgerAnimation(value: sorts)
        .ledgerAnimation(value: query)
        .ledgerAnimation(value: rows)
        .ledgerAnimation(value: results.sections)
        .ledgerAnimation(value: modules)
    }

    private func resetPage() {
        query = ""
        sorts = ShelfSortPreferences()
        menu = nil
        flow.selection.exit()
        filter = .all
    }

    private func locationPicker(_ groups: RecordGroups) -> some View {
        let domestic = groups.count(in: .domestic)
        let overseas = groups.count(in: .overseas)
        return ObiSegments(values: [.domestic, .overseas], selection: Binding(get: { shelf }, set: { shelf = $0 }), location: true) { location in
            Text(location == .domestic ? "国内  \(domestic)" : "海外  \(overseas)")
        }
        .contentTransition(.opacity)
        .ledgerAnimation(value: domestic)
        .ledgerAnimation(value: overseas)
    }

}
