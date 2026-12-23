// 委托的持久队列与表单提交反馈，对照 web/src/forms/ReservationForms.tsx。
import Foundation
import ObiReserve
import ObiSync
import SwiftUI

@MainActor enum ReserveQueue {
    static func reserve(_ model: LedgerModel) -> PendingOperation? {
        model.pending.first {
            ($0.path == ReserveRequest.reservationsPath || $0.reservationLink.map { $0 != .suggestion } == true)
                && $0.state == .waiting
        }
    }

    static func draft(_ model: LedgerModel, id: String) -> PendingOperation? {
        model.pending.last { operation in
            switch operation.path {
            case ReserveRequest.discardPath:
                return (try? JSONDecoder().decode(DraftReference.self, from: operation.body))?.id == id
            case "/api/records":
                return (try? JSONDecoder().decode(DraftReference.self, from: operation.body))?.purchaseDraft == id
            default: return false
            }
        }
    }

    private struct DraftReference: Decodable {
        let id: String?
        let purchaseDraft: String?
    }

    static func label(_ operation: PendingOperation) -> String {
        operation.state == .waiting ? "已排队" : "待处理"
    }

    static func enqueue(_ model: LedgerModel, _ action: ReserveAction, revision: Int) async throws {
        guard LedgerModules(model.snapshot).trading else { throw ReserveSubmissionError.tradingDisabled }
        guard reserve(model) == nil else { throw ReserveSubmissionError.revisionPending }
        try await enqueue(model, action.request(revision: revision))
    }

    static func enqueue(_ model: LedgerModel, _ request: ReserveRequest) async throws {
        try await model.enqueue(path: request.path, body: request.body, summary: request.summary)
    }
}

enum ReserveSubmissionError: LocalizedError {
    case revisionPending, tradingDisabled, selectionChanged, draftChanged

    var errorDescription: String? {
        switch self {
        case .revisionPending: "已有委托改动排队，请同步后再试"
        case .tradingDisabled: "请先在设置中启用「二手交易」模块"
        case .selectionChanged: "专辑状态已变更，请重新选择"
        case .draftChanged: "这张买入草稿已经入账或被丢弃，请关闭表单"
        }
    }
}

struct ReserveSheet<Fields: View>: View {
    let title: String
    let submitTitle: String?
    let canSubmit: Bool
    var closeTitle = "取消"
    var submit: (() async throws -> Void)?
    @ViewBuilder let fields: () -> Fields

    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ObiForm {
                fields()
                if let error {
                    Label(error, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.secondary).entryTransition()
                }
            }
            .disabled(saving)
            .ledgerAnimation(value: error)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(closeTitle) { dismiss() }.disabled(saving)
                }
                if let submitTitle, let submit {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(submitTitle) { perform(submit) }
                            .disabled(saving || !canSubmit)
                            .contentTransition(.opacity)
                    }
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .sensoryFeedback(.error, trigger: error) { _, new in new != nil }
    }

    private func perform(_ work: @escaping () async throws -> Void) {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await work()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
            }
            catch { self.error = error.localizedDescription }
        }
    }
}

struct ReserveQueueRow: View {
    let operation: PendingOperation
    let showPending: () -> Void

    var body: some View {
        Group {
            if operation.state == .waiting {
                Label("已排队", systemImage: "clock")
            } else {
                Button(action: showPending) { Label("待处理", systemImage: "exclamationmark.circle") }
            }
        }
        .foregroundStyle(.secondary)
        .contentTransition(.opacity)
        .ledgerAnimation(value: operation.state)
    }
}

struct ReserveSheetRoute: Identifiable {
    let page: ReserveRoute
    let revision: Int
    var id: String { page.id }
}

enum ReserveRoute: Identifiable {
    case addMine, add(ReservePerson, ReserveOrder), newOrder(ReservePerson?), order(ReservePerson, ReserveOrder)
    case person(ReservePerson), item(ReserveTarget), entry(ReserveEntryContext), deliver(ReserveDelivery)

    var id: String {
        switch self {
        case .addMine: "add-mine"
        case .add(_, let order): "add-" + order.id
        case .newOrder(let person): "new-" + (person?.id ?? "")
        case .order(_, let order): "order-" + order.id
        case .person(let person): "person-" + person.id
        case .item(let target): "item-" + target.id
        case .entry(let context): "entry-" + context.id
        case .deliver(let delivery): "deliver-" + delivery.personID
        }
    }
}

struct ReserveFeedback: Equatable {
    let id = UUID()
    var error: String? = nil
}
