// 交易表单共用的确认、取消与队列反馈，对照 web/src/forms/{SaleForm,SaleCostsForm,ConfirmForm}.tsx。
import Network
import ObiSync
import ObiTrade
import SwiftUI
import UIKit

struct TradeForm<Fields: View>: View {
    let ledger: LedgerModel
    let title: String
    let submitTitle: String
    var role: ButtonRole?
    var canSubmit = true
    var edited = false
    var issue: TradeIssue?
    let request: () throws -> TradeRequest
    var onQueued: () -> Void = {}
    @ViewBuilder let fields: () -> Fields

    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var validated = false
    @State private var failure: String?
    @State private var discard = false

    var body: some View {
        NavigationStack {
            ObiForm {
                if let message = failure ?? (validated ? issue.map(TradePresentation.issueMessage) : nil) {
                    Section {
                        Label(message, systemImage: "exclamationmark.circle")
                            .contentTransition(.opacity).entryTransition()
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                }
                fields()
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .disabled(saving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { if edited { discard = true } else { dismiss() } }
                        .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(submitTitle, role: role, action: submit)
                        .contentTransition(.opacity)
                        .disabled(saving || !canSubmit)
                }
            }
            .confirmationDialog("放弃未保存的修改？", isPresented: $discard, titleVisibility: .visible) {
                Button("放弃修改", role: .destructive) { dismiss() }
                Button("继续编辑", role: .cancel) {}
            }
            .ledgerAnimation(value: failure ?? (validated ? issue.map(TradePresentation.issueMessage) : nil))
            .ledgerAnimation(value: submitTitle)
        }
        .interactiveDismissDisabled(saving || edited)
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
                dismiss()
            } catch {
                failure = error.localizedDescription
                saving = false
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }
}

/// 报价任务随当前连接、原售出日及网络状态取消或替换。
struct TradeRatePreview<Content: View>: View {
    let ledger: LedgerModel
    let quoteDate: (Bool) -> String?
    @ViewBuilder let content: (Bool, TradeRateQuote?) -> Content

    @State private var pathAvailable: Bool?
    @State private var response: Response?

    private struct Key: Equatable {
        let date: String
        let client: ObjectIdentifier
    }

    private struct Response {
        let key: Key
        let quote: TradeRateQuote?
    }

    var body: some View {
        let client = ledger.apiClient
        let online = client != nil && ledger.phase != .offline && ledger.phase != .needsLogin && pathAvailable != false
        let key = client.flatMap { client in quoteDate(online).map { Key(date: $0, client: ObjectIdentifier(client)) } }
        content(online, response?.key == key ? response?.quote : nil)
            .task(id: key) {
                response = nil
                guard let key, let client else { return }
                let quote = await TradeRateClient(client: client).quote(for: key.date, isOnline: true)
                guard !Task.isCancelled else { return }
                response = Response(key: key, quote: quote)
            }
            .task { await monitorPath() }
    }

    private func monitorPath() async {
        let monitor = NWPathMonitor()
        let (paths, continuation) = AsyncStream<Bool>.makeStream(bufferingPolicy: .bufferingNewest(1))
        monitor.pathUpdateHandler = { continuation.yield($0.status == .satisfied) }
        monitor.start(queue: DispatchQueue(label: "obi.trade.reachability"))
        defer { monitor.cancel(); continuation.finish() }
        for await available in paths { pathAvailable = available }
    }
}
