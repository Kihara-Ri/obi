// 把原生确认页接到持久化写队列，对照 web/src/forms/shared.ts、ConfirmForm.tsx。
import ObiFlow
import ObiSync
import SwiftUI
import UIKit

@MainActor @Observable
final class FlowSubmission {
    private(set) var busy = false
    var error: String?

    func send(_ request: () throws -> FlowRequest, to model: LedgerModel) async -> Bool {
        guard !busy else { return false }
        busy = true
        error = nil
        defer { busy = false }
        do {
            let request = try request()
            if !model.pending.contains(where: {
                $0.path == request.path && $0.body == request.body && $0.state == .waiting
            }) {
                try await model.enqueue(path: request.path, body: request.body, summary: request.summary)
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}

struct FlowFeedback: ViewModifier {
    @Bindable var submission: FlowSubmission
    let blocksDismissal: Bool

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(submission.busy || blocksDismissal)
            .sensoryFeedback(.error, trigger: submission.error) { _, message in message != nil }
            .alert("操作失败", isPresented: Binding(
                get: { submission.error != nil },
                set: { if !$0 { submission.error = nil } }
            )) {
                Button("好") { submission.error = nil }
            } message: {
                Text(submission.error ?? "")
            }
    }
}

extension View {
    func flowFeedback(_ submission: FlowSubmission, blocksDismissal: Bool = false) -> some View {
        modifier(FlowFeedback(submission: submission, blocksDismissal: blocksDismissal))
    }

    /// 表单关闭后由调用者显示账本反馈，关闭前只反馈持久化入队。
    func flowToolbar(title: String, disabled: Bool, submission: FlowSubmission, dirty: Bool = false,
                     cancel: @escaping () -> Void, save: @escaping () -> Void) -> some View {
        modifier(FlowFormToolbar(title: title, disabled: disabled, submission: submission, dirty: dirty,
                                 cancel: cancel, save: save))
    }
}

private struct FlowFormToolbar: ViewModifier {
    let title: String
    let disabled: Bool
    let submission: FlowSubmission
    let dirty: Bool
    let cancel: () -> Void
    let save: () -> Void
    @State private var confirmDiscard = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        if dirty { confirmDiscard = true } else { cancel() }
                    }
                    .disabled(submission.busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(title, action: save).disabled(disabled || submission.busy)
                }
            }
            .confirmationDialog("还没有保存，确定放弃这次修改吗？", isPresented: $confirmDiscard,
                                titleVisibility: .visible) {
                Button("放弃修改", role: .destructive, action: cancel)
                Button("取消", role: .cancel) {}
            }
            .flowFeedback(submission, blocksDismissal: dirty)
    }
}

struct FlowQueueStatus: View {
    let ledger: LedgerModel
    let operations: [PendingOperation]

    var body: some View {
        let feedback = FlowQueuePresentation(operations)
        Group {
            if feedback == .rejected {
                NavigationLink {
                    PendingOperationsView(model: ledger)
                } label: {
                    Label("待处理", systemImage: "exclamationmark.triangle")
                }
                .entryTransition()
            }
            if operations.contains(where: { $0.state == .waiting }) {
                Label("已排队", systemImage: "clock")
                    .foregroundStyle(.secondary)
                    .entryTransition()
            }
        }
        .contentTransition(.opacity)
        .sensoryFeedback(.error, trigger: feedback) { _, next in next == .rejected }
        .ledgerAnimation(value: feedback)
    }
}
