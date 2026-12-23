// 买入数据随账本同步，排队时只显示状态，对照 web/src/forms/detail/ManagePage.tsx。
import ObiCore
import ObiEntry
import ObiSync
import SwiftUI

struct CopyPurchaseDetails: View {
    let record: Record
    let model: LedgerModel

    var body: some View {
        let updates = model.pending.filter {
            RecordChanges.purchaseTarget(path: $0.path, body: $0.body) == record.id && record.id != nil
        }
        ObiSection("买入") {
            if updates.isEmpty {
                let fields = CopyDetailPresentation.purchaseFields(record, shipments: model.snapshot.shipments)
                let paid = fields.contains { $0.0 == "实付" && $0.1 != nil } ? "实付" : "金额"
                ObiFieldRows(fields: fields, strong: ["折合成本"],
                             notes: ShelfPayment(record).converted.map { [paid: $0] } ?? [:])
                    .entryTransition()
            } else {
                FlowQueueStatus(ledger: model, operations: updates).padding(.vertical, 9)
            }
        }
        .ledgerAnimation(value: updates)
    }
}
