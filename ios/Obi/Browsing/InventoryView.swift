// 国内与海外库存共享同一列表，关闭跨境流通时使用合并后的收藏。
import ObiCore
import ObiSync
import SwiftUI

struct InventoryView: View {
    let model: LedgerModel
    let covers: CoverLoader?

    @State private var shelf: ShelfGroup = .domestic
    @State private var query = ""

    var body: some View {
        let modules = LedgerModules(model.snapshot)
        let groups = RecordGroups(records: model.snapshot.records)
        let records = modules.circulation && shelf == .overseas
            ? groups[.overseas]
            : groups.domesticShelf(circulationEnabled: modules.circulation)
        let results = InventorySearch.filter(records, query: query).compactMap(ShelfEntry.init)
        List {
            if modules.circulation {
                Picker("库存位置", selection: $shelf) {
                    Text("国内").tag(ShelfGroup.domestic)
                    Text("海外").tag(ShelfGroup.overseas)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }
            if results.isEmpty {
                if query.whenFilled == nil {
                    ContentUnavailableView("暂无收藏", systemImage: "opticaldisc")
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
            ForEach(results) { entry in
                NavigationLink(value: entry.id) {
                    CopyRow(record: entry.record, covers: covers, lastSynced: model.lastSynced,
                            amount: modules.acquisition ? entry.record.cost?.formatted(as: .cny) ?? "—" : nil,
                            amountLabel: "成本")
                }
            }
        }
        .navigationTitle(modules.circulation ? "库存" : "我的收藏")
        .searchable(text: $query, prompt: "专辑名、艺人、唱片编号、条码")
        .copyDetails(model: model, covers: covers)
        .refreshable { await model.refresh() }
        .onChange(of: modules.circulation) { _, enabled in
            if !enabled { shelf = .domestic }
        }
        .ledgerAnimation(value: results)
        .ledgerAnimation(value: modules)
    }
}
