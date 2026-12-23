// 待确认买入草稿卡片与写入反馈，对照 web/src/pages/PurchaseDrafts.tsx。
import ObiReserve
import ObiSync
import SwiftUI

struct PurchaseDraftsView: View {
    let model: LedgerModel
    let covers: CoverLoader?
    let reauthorize: (() async -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var discard: PurchaseDraft?
    @State private var edit: PurchaseDraft?
    @State private var pendingShown = false
    @State private var writing: Set<String> = []
    @State private var feedback: ReserveFeedback?

    private var drafts: [PurchaseDraft] { PurchaseDraft.read(model.snapshot) }

    var body: some View {
        NavigationStack {
            ObiList {
                if drafts.isEmpty { ContentUnavailableView("暂无待确认买入", systemImage: "tray").entryTransition() }
                ForEach(drafts) { draft in
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            information(draft)
                            if let operation = ReserveQueue.draft(model, id: draft.id) {
                                ReserveQueueRow(operation: operation) { pendingShown = true }.entryTransition()
                            } else {
                                actions(draft).entryTransition()
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                    }
                    .entryTransition()
                }
                if let error = feedback?.error { Label(error, systemImage: "exclamationmark.circle").entryTransition() }
            }
            .navigationTitle("待确认买入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .refreshable { await model.refresh() }
            .ledgerAnimation(value: drafts)
            .ledgerAnimation(value: model.pending)
            .ledgerAnimation(value: feedback)
        }
        .sensoryFeedback(trigger: feedback) { _, new in new?.error == nil ? .success : .error }
        .sheet(item: $edit) { draft in
            AddRecordView(ledger: model, catalog: entryCatalog(ledger: model), covers: covers,
                          reauthorize: reauthorize, reserve: .draft(draft), onSaved: { _ in })
        }
        .sheet(isPresented: $pendingShown) { NavigationStack { PendingOperationsView(model: model) } }
        .confirmationDialog("确认丢弃", isPresented: Binding(
            get: { discard != nil }, set: { if !$0 { discard = nil } }
        ), titleVisibility: .visible, presenting: discard) { draft in
            Button("确认丢弃", role: .destructive) { discardDraft(draft) }
            Button("取消", role: .cancel) {}
        } message: { draft in
            Text(draft.title)
        }
    }

    private func information(_ draft: PurchaseDraft) -> some View {
        VStack(alignment: .leading) {
            Text(draft.title).obiType(.body, .semibold)
            Text(draft.artist).foregroundStyle(.secondary)
            if !draft.details.isEmpty { Text(draft.details).obiType(.control) }
            if let note = draft.note, !note.isEmpty { Text(note).obiType(.control).foregroundStyle(.secondary) }
            if let url = draft.url {
                Link("商品页", destination: url).obiType(.control).buttonStyle(.borderless).entryTransition()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.opacity)
        .ledgerAnimation(value: draft)
    }

    private func actions(_ draft: PurchaseDraft) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { reconcileButton(draft); discardButton(draft) }
            VStack(alignment: .leading) { reconcileButton(draft); discardButton(draft) }
        }
        .disabled(writing.contains(draft.id))
    }

    private func reconcileButton(_ draft: PurchaseDraft) -> some View {
        Button("核对入账") { edit = draft }
            .buttonStyle(.borderedProminent)
    }

    private func discardButton(_ draft: PurchaseDraft) -> some View {
        Button("丢弃") { discard = draft }
            .buttonStyle(.bordered)
            .tint(.red)
    }

    private func discardDraft(_ draft: PurchaseDraft) {
        guard LedgerModules(model.snapshot).acquisition, ReserveQueue.draft(model, id: draft.id) == nil,
              writing.insert(draft.id).inserted else { return }
        Task {
            defer { writing.remove(draft.id) }
            do {
                try await ReserveQueue.enqueue(model, ReserveRequest.discard(draft.id))
                feedback = ReserveFeedback()
            } catch { feedback = ReserveFeedback(error: error.localizedDescription) }
        }
    }
}
