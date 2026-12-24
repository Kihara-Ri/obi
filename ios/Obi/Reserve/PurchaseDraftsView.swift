// 待确认买入草稿卡片与写入反馈，对照 web/src/pages/PurchaseDrafts.tsx。
import ObiReserve
import ObiSync
import SwiftUI

struct PurchaseDraftsView: View {
    let model: LedgerModel
    let covers: CoverLoader?
    let reauthorize: (() async -> Void)?
    @State private var leaving = false
    @State private var discard: PurchaseDraft?
    @State private var edit: PurchaseDraft?
    @State private var pendingShown = false
    @State private var writing: Set<String> = []
    @State private var feedback: ReserveFeedback?

    private var drafts: [PurchaseDraft] { PurchaseDraft.read(model.snapshot) }

    var body: some View {
        ObiPanelForm(title: "待确认买入", submitTitle: nil, closeTitle: "关闭", message: feedback?.error,
                     leaving: $leaving, submit: {}) {
            if drafts.isEmpty {
                Section { ContentUnavailableView("暂无待确认买入", systemImage: "tray") }.obiBareRows().entryTransition()
            } else {
                Section {
                    ForEach(drafts) { draft in
                        VStack(alignment: .leading, spacing: 10) {
                            information(draft)
                            if let operation = ReserveQueue.draft(model, id: draft.id) {
                                ReserveQueueRow(operation: operation) { pendingShown = true }.entryTransition()
                            } else {
                                actions(draft).entryTransition()
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                        .entryTransition()
                    }
                } header: {
                    Text("Agent 记下的，核对后保存才入账").obiType(.caption).foregroundStyle(ObiInk.muted).obiFormMargin(bottom: 8)
                }
            }
        }
        .refreshable { await model.refresh() }
        .ledgerAnimation(value: drafts)
        .ledgerAnimation(value: model.pending)
        .obiEditPanel(height: drafts.count > 2 ? nil : 0.6)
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
        VStack(alignment: .leading, spacing: 2) {
            Text(draft.title).obiType(.album, .semibold).foregroundStyle(ObiInk.text)
            Text(draft.artist)
            if !draft.details.isEmpty { Text(draft.details) }
            if let note = draft.note, !note.isEmpty { Text(note) }
        }
        .obiType(.caption).foregroundStyle(ObiInk.muted)
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.opacity)
        .ledgerAnimation(value: draft)
    }

    private func actions(_ draft: PurchaseDraft) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { buttons(draft) }
            VStack(alignment: .trailing, spacing: 6) { buttons(draft) }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .disabled(writing.contains(draft.id))
    }

    @ViewBuilder private func buttons(_ draft: PurchaseDraft) -> some View {
        if let url = draft.url {
            Link("商品页", destination: url).buttonStyle(ObiActionStyle(primary: false))
        }
        Button("丢弃") { discard = draft }.buttonStyle(ObiActionStyle(primary: false, quiet: true))
        Button("核对入账") { edit = draft }.buttonStyle(ObiActionStyle(primary: true))
    }

    private func discardDraft(_ draft: PurchaseDraft) {
        guard LedgerModules(modules: model.tables.modules).acquisition, ReserveQueue.draft(model, id: draft.id) == nil,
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
