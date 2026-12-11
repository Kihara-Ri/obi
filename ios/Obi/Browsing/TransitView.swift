// 海外在途、页首汇总和最近签收，对照 web/src/pages/TransitPage.tsx 和 ShipmentCard.tsx。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct TransitView: View {
    let model: LedgerModel
    let covers: CoverLoader?

    var body: some View {
        let read = ShipmentReadModel(snapshot: model.snapshot)
        let inTransit = read.inTransit
        let arrived = read.recentlyArrived
        let queue = FlowQueuePresentation.operations(model.pending, paths: ["/api/shipments"])
        List {
            FlowQueueStatus(ledger: model, operations: queue)
            TransitSummaryRow(summary: read.summary)
            if inTransit.isEmpty && arrived.isEmpty {
                ContentUnavailableView("没有在途包裹", systemImage: "airplane",
                                       description: Text("在海外库存勾选多张专辑，打包为一趟运输。"))
                    .entryTransition()
            }
            ForEach(inTransit, id: \.id) { shipment in
                ShipmentCardView(shipment: shipment, ledger: model, covers: covers)
                    .entryTransition()
            }
            if !inTransit.isEmpty || !arrived.isEmpty {
                Section("最近签收 · 可回滚") {
                    if arrived.isEmpty { Text("暂无已签收包裹。").entryTransition() }
                    ForEach(arrived, id: \.id) { shipment in
                        ShipmentCardView(shipment: shipment, ledger: model, covers: covers)
                            .entryTransition()
                    }
                }
            }
        }
        .navigationTitle("海外在途")
        .copyDetails(model: model, covers: covers)
        .refreshable { await model.refresh() }
        .ledgerAnimation(value: inTransit)
        .ledgerAnimation(value: arrived)
        .ledgerAnimation(value: queue)
    }
}

private struct TransitSummaryRow: View {
    let summary: TransitSummary

    var body: some View {
        VStack(alignment: .leading) {
            Text("\(summary.shipmentCount) 个在途包裹 · \(summary.copyCount) 张专辑")
            Text("\(summary.feeLabel)合计 \(summary.total.map { formatAmount($0) } ?? "待补")")
                .font(.headline)
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.numericText())
        .ledgerAnimation(value: summary)
    }
}
