// 添加专辑的导航、缺项和提交，对照 web/src/forms/RecordForm.tsx 与 record/{ReserveLink,DraftLink}.tsx。
import ObiCore
import ObiEntry
import ObiNetwork
import ObiSync
import SwiftUI

struct AddRecordView: View {
    let ledger: LedgerModel
    let catalog: CatalogService
    let covers: CoverLoader?
    let reauthorize: (() async -> Void)?
    let reserve: ReserveEntryContext?
    let onSaved: (String) -> Void
    private let fromCatalog: Bool

    @State private var model: RecordEntryModel
    @State private var initial: RecordDraft
    @State private var reserveMatch: ReserveMatch?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focus: EntryAnchor?
    @AccessibilityFocusState private var announced: EntryAnchor?
    @State private var saving = false
    @State private var coverEditing = false
    @State private var photoImporting = false
    @State private var confirmDiscard = false
    @State private var queueError: String?
    @State private var preparationError: String?
    @State private var focusRequest: UUID?
    @State private var inputFocus: EntryInputFocus?

    init(ledger: LedgerModel, catalog: CatalogService, covers: CoverLoader?,
         reauthorize: (() async -> Void)?, reserve: ReserveEntryContext? = nil,
         prefilledModel: RecordEntryModel? = nil, onSaved: @escaping (String) -> Void) {
        self.ledger = ledger
        self.catalog = catalog
        self.covers = covers
        self.reauthorize = reauthorize
        self.onSaved = onSaved
        self.reserve = reserve
        let modules = EntryModules(Modules(ledger.snapshot.modules ?? .object([])))
        fromCatalog = prefilledModel != nil
        let model = prefilledModel ?? RecordEntryModel(catalog: catalog, modules: modules)
        if let reserve { model.applyPrefill(reserve.prefill) }
        _model = State(initialValue: model)
        _initial = State(initialValue: model.draft)
    }

    private var edited: Bool {
        fromCatalog || model.draft != initial || !model.queryText.isEmpty || !model.photos.isEmpty || photoImporting
    }

    private var needs: [EntryNeed] {
        var needs = model.needs
        if photoImporting && !needs.contains(.photos) { needs.append(.photos) }
        guard coverEditing, !needs.contains(.cover) else { return needs }
        if let photos = needs.firstIndex(of: .photos) {
            return Array(needs[..<photos]) + [.cover, .photos]
        }
        return needs + [.cover]
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    ReserveEntryBanner(context: reserve)
                    EntryPhotoSection(model: model, importing: $photoImporting, announced: $announced)
                    RecordLookupSection(model: model, catalog: catalog, covers: covers,
                                        requiresLogin: ledger.phase == .needsLogin, focus: $focus,
                                        announced: $announced, coverEditing: $coverEditing)
                    if model.showCopyCard {
                        EntryCopySection(model: model, focus: $focus, announced: $announced)
                            .entryTransition()
                    }
                    if model.modules.acquisition || model.modules.circulation {
                        EntryPurchaseSection(model: model, catalog: catalog, records: ledger.snapshot.records,
                                             focus: $focus, announced: $announced)
                    }
                    EntryRemarks(model: model, focus: $focus)
                }
                .environment(\.entryInputFocus, inputFocus)
                .disabled(saving)
                .scrollDismissesKeyboard(.interactively)
                .ledgerAnimation(value: model.showCopyCard)
                .safeAreaInset(edge: .bottom, spacing: 0) { footer(proxy) }
            }
            .navigationTitle("添加专辑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        if edited { confirmDiscard = true } else { abandon() }
                    }
                    .disabled(saving)
                }
            }
        }
        .task { await reserve?.search(model) }
        .reserveMatchDialog($reserveMatch, ledger: ledger, confirm: confirmReserve, cancel: finishSaving)
        .interactiveDismissDisabled(edited || saving)
        .confirmationDialog("放弃这次录入？", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("放弃录入", role: .destructive, action: abandon)
            Button("继续录入", role: .cancel) {}
        }
        .alert("保存并入库", isPresented: Binding(
            get: { preparationError != nil }, set: { if !$0 { preparationError = nil } }
        )) {
            Button("好", role: .cancel) { if saving { finishSaving() } }
        } message: { Text(preparationError ?? "") }
        .onChange(of: ledger.apiClient.map(ObjectIdentifier.init)) { _, connection in
            guard connection != nil, case .invalid(let message) = model.flow.state,
                  message == APIError.requiresLogin.errorDescription else { return }
            model.cancelSearch()
        }
    }

    private func footer(_ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if ledger.phase == .needsLogin {
                ReserveEntryAuthorization(ledger: ledger, reauthorize: reauthorize).entryTransition()
            }
            NeedChipsBar(items: needs.map { NeedChip(key: $0.key, label: $0.label) }) { key in
                if let need = EntryNeed(rawValue: key) { go(to: need, proxy: proxy) }
            }
            .disabled(saving)
            if let queueError {
                Text(queueError).font(.footnote).foregroundStyle(Color(uiColor: .systemRed))
                    .contentTransition(.opacity).entryTransition()
            }
            Button {
                queueError = nil
                if let first = needs.first { go(to: first, proxy: proxy) }
                else { submit() }
            } label: {
                Text(saving ? "正在保存…" : "保存并入库")
                    .contentTransition(.opacity)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(needs.isEmpty ? .accentColor : .gray)
            .disabled(saving)
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(.bar)
        .ledgerAnimation(value: needs.isEmpty)
        .ledgerAnimation(value: queueError)
        .ledgerAnimation(value: ledger.phase == .needsLogin)
    }

    private func go(to need: EntryNeed, proxy: ScrollViewProxy) {
        let anchor = EntryAnchor(need)
        let request = UUID()
        focusRequest = request
        inputFocus = nil
        if focus != anchor { focus = nil }
        withAnimation(reduceMotion ? nil : LedgerMotion.layout, completionCriteria: .removed) {
            proxy.scrollTo(anchor, anchor: .center)
        } completion: {
            guard focusRequest == request else { return }
            announced = anchor
            guard anchor.acceptsInputFocus, need != .reading else { return }
            if anchor.receivesInputRequest {
                inputFocus = EntryInputFocus(id: request, anchor: anchor)
            } else {
                focus = anchor
            }
        }
    }

    private func submit() {
        guard !saving else { return }
        focus = nil
        let request: (path: String, body: Data, summary: String)
        do { request = try ReserveEntryWorkflow.request(model, context: reserve, ledger: ledger) }
        catch { preparationError = error.localizedDescription; return }
        saving = true
        Task {
            do {
                reserveMatch = try await ReserveEntryWorkflow.enqueue(request, context: reserve, ledger: ledger,
                                                                      entry: model.draft, allowsWaiting: !model.isOffline)
                if reserveMatch == nil { finishSaving() }
            } catch {
                queueError = error.localizedDescription
                saving = false
            }
        }
    }

    private func finishSaving() { onSaved(model.draft.status); dismiss() }

    private func confirmReserve(_ match: ReserveMatch) {
        ReserveEntryWorkflow.finish(match, in: ledger, saved: finishSaving) { preparationError = $0 }
    }

    private func abandon() { model.cancelSearch(); dismiss() }
}
