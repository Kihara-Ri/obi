// 海外在途、页首汇总和最近签收，对照 web/src/pages/TransitPage.tsx 和 ShipmentCard.tsx。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct TransitView: View {
    let model: LedgerModel
    let covers: CoverLoader?
    let openOverseas: () -> Void
    @Namespace private var parcels
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let read = ShipmentReadModel(snapshot: model.snapshot)
        let inTransit = read.inTransit
        let arrived = read.recentlyArrived
        let queue = FlowQueuePresentation.operations(model.pending, paths: ["/api/shipments"])
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                FlowQueueStatus(ledger: model, operations: queue)
                TransitSummaryRow(summary: read.summary)
                    .padding(.horizontal, 19).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading).obiPanel(14)
                    .padding(.bottom, 4)
                if inTransit.isEmpty && arrived.isEmpty {
                    OrderEmpty(symbol: "✈", title: "没有在途包裹", message: "在海外库存勾选多张专辑，打包为一趟运输。",
                               button: "去海外库存", action: openOverseas).entryTransition()
                } else {
                    cards(inTransit)
                    HStack(spacing: 8) {
                        Text("最近签收 · 可回滚").obiType(.caption, .semibold).foregroundStyle(ObiInk.muted)
                        ObiInk.line.frame(height: 1)
                    }.frame(minHeight: 19).padding(.top, 8).entryTransition()
                    if arrived.isEmpty {
                        Text("暂无已签收包裹。").obiType(.caption).foregroundStyle(ObiInk.muted).entryTransition()
                    }
                    cards(arrived)
                }
            }.padding(.horizontal, 16).padding(.bottom, 104)
        }
        .obiTitle("海外在途")
        .refreshable { await model.refresh() }
        .ledgerAnimation(value: inTransit)
        .ledgerAnimation(value: arrived)
        .ledgerAnimation(value: queue)
    }

    private func cards(_ shipments: [Shipment]) -> some View {
        ForEach(shipments, id: \.id) { shipment in
            if let id = shipment.id {
                ShipmentCardView(shipment: shipment, ledger: model, covers: covers)
                    .matchedGeometryEffect(id: id, in: parcels, properties: reduced ? [] : .position)
                    .entryTransition()
            }
        }
    }
}

private struct TransitSummaryRow: View {
    let summary: TransitSummary

    var body: some View {
        TagLines(gap: 18) {
            Text("\(Text(String(summary.shipmentCount)).bold().foregroundColor(ObiInk.text)) 个在途包裹")
            Text("\(Text(String(summary.copyCount)).bold().foregroundColor(ObiInk.text)) 张专辑")
            let total = summary.total.map { formatAmount($0) } ?? (summary.pending ? "待折算" : "待补")
            Text("\(summary.feeLabel)合计 \(Text(total).bold().foregroundColor(ObiInk.text))")
        }
        .obiType(.control).foregroundStyle(ObiInk.muted).frame(minHeight: 20)
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.numericText())
        .ledgerAnimation(value: summary)
    }
}
