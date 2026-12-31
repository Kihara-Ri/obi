// 管理页「买入」卡片：折合成本放大在最前，下面是怎么算出来的，日期、渠道、汇率收成一行图标短句。
// 买入数据随账本同步，排队时只显示状态。对照 web/src/forms/detail/PurchaseSection.tsx。
import ObiCore
import ObiEntry
import ObiSync
import SwiftUI

struct CopyPurchaseDetails: View {
    let record: Record
    let model: LedgerModel
    var edit: ObiSectionEdit?

    var body: some View {
        let updates = model.pending.filter {
            RecordChanges.purchaseTarget(path: $0.path, fields: $0.fields) == record.id && record.id != nil
        }
        ObiSection("买入", icon: .web(.moduleReceipt), edit: edit) {
            if updates.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    figure
                    rows
                    facts.padding(.top, 8)
                }
                .entryTransition()
            } else {
                FlowQueueStatus(ledger: model, operations: updates).padding(.vertical, 9)
            }
        }
        .ledgerAnimation(value: updates)
        .ledgerAnimation(value: record)
    }

    private var figure: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(CopyDetailPresentation.purchaseCost(record)).obiType(.amount, .bold).foregroundStyle(ObiInk.text)
                .monospacedDigit().contentTransition(.numericText())
            Text(CopyDetailPresentation.purchaseCostCaption(record)).obiType(.caption).foregroundStyle(ObiInk.muted)
        }
        .padding(.bottom, 2)
        .accessibilityElement(children: .combine)
    }

    private var rows: some View {
        let shipments = model.tables.shipments
        let fields = CopyDetailPresentation.purchaseFields(record, shipments: shipments)
        return ObiFieldRows(fields: fields,
                            notes: ShelfPayment(record).converted.map { [fields[0].0: $0] } ?? [:],
                            details: CopyDetailPresentation.purchaseDetails(record, shipments: shipments))
    }

    private var facts: some View {
        TagLines(gap: 14, centered: true) {
            ForEach(CopyDetailPresentation.purchaseFacts(record)) { fact in
                HStack(spacing: 5) {
                    switch fact.kind {
                    case .date: ObiIcon("calendar", 14).foregroundStyle(ObiInk.faint)
                    case .shop: OrderChannel(name: fact.text)
                    case .rate: ObiIcon(.web(.moduleYen), 14).foregroundStyle(ObiInk.faint)
                    }
                    Text(fact.text).monospacedDigit().contentTransition(.opacity)
                }
                .accessibilityElement(children: .ignore).accessibilityLabel(fact.kind.rawValue + " " + fact.text)
                .entryTransition()
            }
        }
        .obiType(.caption).foregroundStyle(ObiInk.muted)
    }
}
