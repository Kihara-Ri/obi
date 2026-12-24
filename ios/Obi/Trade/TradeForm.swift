// 交易表单共用的确认、取消与队列反馈，对照 web/src/forms/{SaleForm,SaleCostsForm,ConfirmForm}.tsx。
import ObiSync
import ObiTrade
import SwiftUI
import UIKit

struct TradeForm<Fields: View>: View {
    let ledger: LedgerModel
    let title: String
    let submitTitle: String
    var canSubmit = true
    var edited = false
    var issue: TradeIssue?
    let request: () throws -> TradeRequest
    var onQueued: () -> Void = {}
    @ViewBuilder let fields: () -> Fields

    @State private var saving = false
    @State private var validated = false
    @State private var failure: String?
    @State private var leaving = false

    private var message: String? { failure ?? (validated ? issue.map(TradePresentation.issueMessage) : nil) }

    var body: some View {
        ObiPanelForm(title: title, submitTitle: submitTitle, canSubmit: canSubmit, edited: edited, busy: saving,
                     message: message, leaving: $leaving, submit: submit, fields: fields)
    }

    private func submit() {
        guard canSubmit, !saving else { return }
        failure = nil
        validated = true
        let write: TradeRequest
        do { write = try request() } catch {
            if !(error is TradeIssue) || issue == nil { failure = error.localizedDescription }
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        saving = true
        Task {
            do {
                try await ledger.enqueue(path: write.path, body: write.body, summary: write.summary)
                onQueued()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                leaving = true
            } catch {
                failure = error.localizedDescription
                saving = false
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }
}
