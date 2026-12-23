// 保留原版本校验，重做冲突时使用新请求标识。
import ObiEntry
import ObiNetwork
import SwiftUI

extension CopyEditView {
    func submit() {
        guard CopyEditKind.canSave(edited: edited, busy: busy) else { return }
        focus = nil
        saving = true
        Task {
            defer { saving = false }
            do {
                guard account == ledger.account else { throw APIError.requiresLogin }
                let request = try makeRequest()
                if let original = route.rejected {
                    guard request.path == original.path else { throw APIError.invalidAPIPath }
                    try await ledger.redoRecordEdit(original, body: request.body, summary: request.summary)
                } else {
                    try await ledger.enqueue(path: request.path, body: request.body, summary: request.summary, allowUndo: true)
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                close()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    func makeRequest() throws -> RecordChange {
        switch route.kind {
        case .metadata, .cover: try RecordChanges.metadata(record: record, draft: model.draft, photos: model.photos)
        case .correction: try RecordChanges.correction(record: record, title: title, catalogNumber: catalogNumber)
        case .purchase: try RecordChanges.purchase(record: record, draft: model.draft)
        }
    }

    func cancel() { if dirty { confirmDiscard = true } else { close() } }

    func close() {
        recovery.finish(then: leave)
    }

    func leave() {
        model.cancelSearch()
        leaving = true
    }
}
