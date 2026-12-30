// 包裹、上架这类操作面板，把底部面板接到持久化写队列。对照 web/src/forms/{shared.ts,form-feedback.tsx}。
// 外层配 obiEditPanel，关闭后由调用者显示账本反馈。
import ObiCore
import ObiFlow
import ObiShelf
import ObiSync
import SwiftUI

struct FlowPanel<Fields: View>: View {
    let title: String
    let submitTitle: String?
    var closeTitle = "取消"
    var canSubmit = true
    var edited = false
    let ledger: LedgerModel
    /// 返回请求。抛错时显示在底栏上方。
    let request: () throws -> FlowRequest
    var onQueued: () -> Void = {}
    @ViewBuilder let fields: () -> Fields

    @State private var submission = FlowSubmission()
    @State private var leaving = false

    var body: some View {
        ObiPanelForm(title: title, submitTitle: submitTitle, closeTitle: closeTitle, canSubmit: canSubmit, edited: edited,
                     busy: submission.busy, message: submission.error, leaving: $leaving, submit: send, fields: fields)
            .sensoryFeedback(.error, trigger: submission.error) { _, message in message != nil }
    }

    private func send() {
        Task {
            guard await submission.send(request, to: ledger) else { return }
            onQueued()
            leaving = true
        }
    }
}

/// 表单里的专辑，封面加两行文字。
struct FlowAlbums: View {
    let records: [Record]

    var body: some View {
        VStack(spacing: 10) {
            ForEach(StockLots.groups(records, scope: .shipment)) { group in
                HStack(spacing: 10) {
                    SaleAlbumLine(record: group.representative, showsCost: false)
                    if group.records.count > 1 {
                        Text("×\(group.records.count)").obiType(.caption, .semibold).monospacedDigit()
                    }
                }.entryTransition()
            }
        }
        .ledgerAnimation(value: records)
    }
}
