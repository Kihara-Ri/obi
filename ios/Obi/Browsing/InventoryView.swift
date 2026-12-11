// 原生库存与多选，对照 web/src/pages/ShelfPage.tsx、BulkBar.tsx。
import ObiCore
import ObiEntry
import ObiFlow
import ObiSync
import SwiftUI

struct InventoryView: View {
    let model: LedgerModel
    let covers: CoverLoader?
    let reauthorize: () async -> Void
    let showPending: () -> Void

    @State private var entry: EntrySheet?
    @State private var selection = InventorySelection()
    @State private var flow = InventoryFlowActions()

    private struct EntrySheet: Identifiable {
        let id = UUID()
        let catalog: CatalogService
    }

    @State private var shelf: ShelfGroup = .domestic
    @State private var query = ""

    var body: some View {
        let modules = LedgerModules(model.snapshot)
        let groups = RecordGroups(records: model.snapshot.records)
        let records = modules.circulation && shelf == .overseas
            ? groups[.overseas]
            : groups.domesticShelf(circulationEnabled: modules.circulation)
        let results = InventorySearch.filter(records, query: query).compactMap(ShelfEntry.init)
        let visibleRecords = results.map(\.record)
        let selectable = InventorySelection.selectableIDs(in: visibleRecords)
        let chosen = selection.visibleIDs(in: visibleRecords)
        let actions = InventoryBulkAction.available(selection: selection, results: visibleRecords,
            shelf: modules.circulation && shelf == .overseas ? .overseas : .domestic, snapshot: model.snapshot)
        @Bindable var flow = flow
        let handoffs = model.newRecordHandoffs
        let syncedIDs: Set<CopyLink> = handoffs.isEmpty ? [] : Set(model.snapshot.records.compactMap {
            $0["id"]?.stringValue.map(CopyLink.init)
        })
        let receipts = Dictionary(uniqueKeysWithValues: handoffs.map { ($0.preview.id, CopyLink($0.recordID)) })
        let rows = InventoryEntryItem.rows(results: results, pending: model.pendingNewRecords + handoffs.map(\.preview),
                                          receipts: receipts, syncedIDs: syncedIDs)
        List {
            if modules.circulation {
                Picker("库存位置", selection: $shelf) {
                    Text("国内").tag(ShelfGroup.domestic)
                    Text("海外").tag(ShelfGroup.overseas)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }
            FlowQueueStatus(ledger: model, operations: FlowQueuePresentation.operations(
                model.pending, paths: ["/api/bulk", "/api/shipments", "/api/shipment-update", "/api/listing/details"]))
            InventoryUndoRow(ledger: model, flow: flow)
            if rows.isEmpty {
                if query.whenFilled == nil {
                    ContentUnavailableView("暂无收藏", systemImage: "opticaldisc").entryTransition()
                } else {
                    ContentUnavailableView.search(text: query).entryTransition()
                }
            }
            ForEach(rows) { row in
                if selection.isSelecting, case .record(let entry) = row.content,
                   InventorySelection.selectableIDs(in: [entry.record]).first != nil {
                    FlowSelectionRow(selected: entry.record.id.map(selection.ids.contains) == true,
                                     toggle: { selection.toggle(entry.record) }) {
                        CopyRow(record: entry.record, covers: covers, lastSynced: model.lastSynced,
                                amount: modules.acquisition ? entry.record.cost?.formatted(as: .cny) ?? "—" : nil,
                                amountLabel: "成本")
                    }
                    .entryTransition()
                } else {
                    InventoryEntryRow(entry: row, acquisition: modules.acquisition, covers: covers,
                                      lastSynced: model.lastSynced, showPending: showPending)
                        .disabled(selection.isSelecting)
                        .entryTransition()
                }
            }
        }
        .navigationTitle(modules.circulation ? "库存" : "我的收藏")
        .searchable(text: $query, prompt: "专辑名、艺人、唱片编号、条码")
        .copyDetails(model: model, covers: covers)
        .refreshable { await model.refresh() }
        .onChange(of: modules.circulation) { _, enabled in
            if !enabled {
                shelf = .domestic
                selection.exit()
                if flow.sheet?.requiresCirculation == true { flow.sheet = nil }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if selection.isSelecting {
                    Button("取消") { selection.exit() }
                } else if !selectable.isEmpty {
                    Button("选择") { selection.begin() }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if selection.isSelecting {
                    Button(selection.allSelected(in: visibleRecords) ? "全不选" : "全选") {
                        selection.toggleAll(in: visibleRecords)
                    }
                    .disabled(selectable.isEmpty)
                } else if model.apiClient != nil {
                    Button {
                        entry = EntrySheet(catalog: entryCatalog(ledger: model))
                    } label: { Label("添加", systemImage: "plus").labelStyle(.iconOnly) }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selection.isSelecting {
                InventoryBulkBar(ids: chosen, actions: actions, run: { action in
                    Task { await flow.run(action, ledger: model) { selection.exit() } }
                }, extra: { ids in BundleSaleButton(recordIDs: chosen.filter(ids.contains)) { selection.exit() } })
                .disabled(flow.submission.busy)
            }
        }
        .sheet(item: $flow.sheet) { sheet in
            sheet.content(ledger: model) { selection.exit() }
        }
        .flowFeedback(flow.submission)
        .sheet(item: $entry) { item in
            AddRecordView(ledger: model, catalog: item.catalog, covers: covers, reauthorize: reauthorize) { status in
                if modules.circulation { shelf = status == "overseas" ? .overseas : .domestic }
                query = ""
            }
        }
        .ledgerAnimation(value: selection)
        .ledgerAnimation(value: shelf)
        .ledgerAnimation(value: model.pending)
        .ledgerAnimation(value: model.snapshot.audit)
        .ledgerAnimation(value: rows)
        .ledgerAnimation(value: modules)
    }
}
