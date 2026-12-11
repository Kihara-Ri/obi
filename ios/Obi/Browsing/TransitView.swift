// 按发出日期和录入时间列出未签收包裹，沿用包裹内原有副本顺序。
import ObiCore
import ObiSync
import SwiftUI

struct TransitView: View {
    let model: LedgerModel
    let covers: CoverLoader?

    private struct ItemRow: Identifiable {
        enum ID: Hashable { case record(CopyLink), missing(Int) }

        let item: ShipmentItem
        let id: ID

        init(index: Int, item: ShipmentItem) {
            self.item = item
            id = item.recordId.map { .record(CopyLink($0)) } ?? .missing(index)
        }
    }

    var body: some View {
        let shipments = model.snapshot.shipments.map(Shipment.init).filter { $0.status == "transit" }
            .sorted { ($0.date ?? "", $0.createdAt ?? "") < ($1.date ?? "", $1.createdAt ?? "") }
        let entries = model.snapshot.records.map(Record.init).compactMap(ShelfEntry.init)
        let records = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })

        List {
            if shipments.isEmpty {
                ContentUnavailableView("没有在途包裹", systemImage: "airplane")
            }
            ForEach(shipments, id: \.id) { shipment in
                let items = (shipment.items ?? []).enumerated().map(ItemRow.init)
                Section {
                    ForEach(items) { row in
                        if case .record(let id) = row.id, let entry = records[id] {
                            NavigationLink(value: id) {
                                CopyRow(record: entry.record, covers: covers, lastSynced: model.lastSynced,
                                        amount: share(row.item, shipment: shipment),
                                        amountLabel: (shipment.packing?.decimal ?? 0) != 0
                                            ? "运费+打包分摊" : "运费分摊")
                            }
                        } else {
                            Label("副本资料不可用", systemImage: "opticaldisc")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    shipmentHeader(shipment, count: items.count)
                }
            }
        }
        .navigationTitle("海外在途")
        .copyDetails(model: model, covers: covers)
        .refreshable { await model.refresh() }
        .ledgerAnimation(value: shipments)
        .ledgerAnimation(value: entries)
    }

    private func shipmentHeader(_ shipment: Shipment, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            let batch = shipment.batch?.whenFilled.map { "批次 \($0)" }
            Text([batch, shipment.method?.whenFilled].compactMap { $0 }.joined(separator: " · ").whenFilled ?? "包裹")
                .font(.headline)
            let date = shipment.date?.whenFilled.map { "\($0) 发货" }
            Text([date, "\(count) 张"].compactMap { $0 }.joined(separator: " · "))
                .contentTransition(.numericText())
            if let note = shipment.note?.whenFilled { Text(note) }
        }
        .textCase(nil)
        .contentTransition(.opacity)
    }

    private func share(_ item: ShipmentItem, shipment: Shipment) -> String? {
        guard let fee = item.fee else { return nil }
        let cny = formatAmount(fee.decimal + (item.packing?.decimal ?? 0))
        if shipment.currency == .jpy, let original = item.feeOriginal {
            let jpy = original.decimal + (item.packingOriginal?.decimal ?? 0)
            return formatAmount(jpy, currency: .jpy) + "（≈" + cny + "）"
        }
        return cny
    }
}
