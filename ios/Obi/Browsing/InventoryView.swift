// 国内与海外库存共享同一列表，关闭跨境流通时使用合并后的收藏。
import ObiCore
import ObiEntry
import ObiSync
import SwiftUI

struct InventoryView: View {
    let model: LedgerModel
    let covers: CoverLoader?
    let reauthorize: () async -> Void
    let showPending: () -> Void

    @State private var entry: EntrySheet?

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
            if rows.isEmpty {
                if query.whenFilled == nil {
                    ContentUnavailableView("暂无收藏", systemImage: "opticaldisc").entryTransition()
                } else {
                    ContentUnavailableView.search(text: query).entryTransition()
                }
            }
            ForEach(rows) { row in
                InventoryEntryRow(entry: row, acquisition: modules.acquisition, covers: covers,
                                  lastSynced: model.lastSynced, showPending: showPending)
                    .entryTransition()
            }
        }
        .navigationTitle(modules.circulation ? "库存" : "我的收藏")
        .searchable(text: $query, prompt: "专辑名、艺人、唱片编号、条码")
        .copyDetails(model: model, covers: covers)
        .refreshable { await model.refresh() }
        .onChange(of: modules.circulation) { _, enabled in
            if !enabled { shelf = .domestic }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if model.apiClient != nil {
                    Button {
                        entry = EntrySheet(catalog: entryCatalog(ledger: model))
                    } label: { Label("添加", systemImage: "plus").labelStyle(.iconOnly) }
                }
            }
        }
        .sheet(item: $entry) { item in
            AddRecordView(ledger: model, catalog: item.catalog, covers: covers, reauthorize: reauthorize) { status in
                if modules.circulation { shelf = status == "overseas" ? .overseas : .domestic }
                query = ""
            }
        }
        .ledgerAnimation(value: rows)
        .ledgerAnimation(value: modules)
    }
}
