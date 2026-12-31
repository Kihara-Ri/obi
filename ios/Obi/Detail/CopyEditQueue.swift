// 编辑反馈沿用待处理队列，对照 web/src/forms/{RecordForm,RecordCorrectionForm}.tsx。
import ObiEntry
import ObiSync
import SwiftUI

struct CopyEditQueue: View {
    let id: String
    let model: LedgerModel

    var body: some View {
        let entries = model.pending.filter {
            RecordChanges.metadataTarget(path: $0.path, fields: $0.fields) == id
        }
        if !entries.isEmpty { FlowQueueStatus(ledger: model, operations: entries).entryTransition() }
    }
}
