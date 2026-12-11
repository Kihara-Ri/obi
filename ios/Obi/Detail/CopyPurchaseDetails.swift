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
        Group {
            if updates.isEmpty {
                DetailFields(title: "买入", fields: CopyDetailPresentation.purchaseFields(
                    record, shipments: model.snapshot.shipments
                )).entryTransition()
            } else {
                Section("买入") {
                    FlowQueueStatus(ledger: model, operations: updates)
                }
                .entryTransition()
            }
        }
        .ledgerAnimation(value: updates)
    }
}
