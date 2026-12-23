// 交易表单共用的确认、取消与队列反馈，对照 web/src/forms/{SaleForm,SaleCostsForm,ConfirmForm}.tsx。
import ObiSync
import ObiTrade
import SwiftUI
import UIKit

struct TradeForm<Fields: View>: View {
    let ledger: LedgerModel
    let title: String
    let submitTitle: String
    /// 已迁到底部面板的表单传 true，其余仍用顶栏按钮。
    var panel = false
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
    @State private var leaving = false

    private var message: String? { failure ?? (validated ? issue.map(TradePresentation.issueMessage) : nil) }

    var body: some View {
        Group { if panel { drawer } else { plain } }
            .ledgerAnimation(value: message)
            .ledgerAnimation(value: submitTitle)
            .interactiveDismissDisabled((saving || edited) && !leaving)
            // 收起动画中途碰到面板会被弹回，没离开就继续收起，见 CopyEditView。
            .task(id: leaving) {
                while leaving, !Task.isCancelled {
                    dismiss()
                    try? await Task.sleep(for: .milliseconds(700))
                }
            }
    }

    /// 底部面板，取消和主按钮固定在下方，外层由 obiEditPanel 提供。见 D-071。
    private var drawer: some View {
        ObiList(content: fields).obiFormCard()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    Divider()
                    if let message {
                        notice(message).obiType(.control).foregroundStyle(ObiInk.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16).padding(.top, 10)
                    }
                    DrawerBar {
                        cancelButton
                        submitButton.buttonStyle(DrawerButton(primary: true))
                    }
                }
                .background(ObiInk.panel).ledgerAnimation(value: message)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .disabled(saving)
    }

    private var plain: some View {
        NavigationStack {
            ObiForm {
                if let message { Section { notice(message) } }
                fields()
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .disabled(saving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { cancelButton }
                ToolbarItem(placement: .confirmationAction) { submitButton }
            }
        }
    }

    private var cancelButton: some View {
        Button("取消") { if edited { discard = true } else { dismiss() } }
            .disabled(saving)
            .confirmationDialog("放弃未保存的修改？", isPresented: $discard, titleVisibility: .visible) {
                Button("放弃修改", role: .destructive) { leaving = true }
                Button("继续编辑", role: .cancel) {}
            }
    }

    private var submitButton: some View {
        Button(submitTitle, role: role, action: submit)
            .contentTransition(.opacity)
            .disabled(saving || !canSubmit)
    }

    private func notice(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle")
            .contentTransition(.opacity).entryTransition()
            .accessibilityAddTraits(.updatesFrequently)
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
