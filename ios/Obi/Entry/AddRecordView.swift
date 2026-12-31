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
    let batch: BatchPurchase?
    let batchKey: UUID?
    let onCollected: ((JSONValue) -> Void)?

    @State var model: RecordEntryModel
    @State var recovery = EntryRecovery()
    @State var initial: RecordDraft
    @State var reserveMatch: ReserveMatch?

    @Environment(\.dismiss) var dismiss
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @FocusState var focus: EntryAnchor?
    @AccessibilityFocusState var announced: EntryAnchor?
    @State var saving = false
    @State var coverEditing = false
    @State var photoImporting = false
    @State var confirmDiscard = false
    @State var queueError: String?
    @State var preparationError: String?
    @State var focusRequest: UUID?
    @State var inputFocus: EntryInputFocus?

    init(ledger: LedgerModel, catalog: CatalogService, covers: CoverLoader?,
         reauthorize: (() async -> Void)?, reserve: ReserveEntryContext? = nil,
         prefilledModel: RecordEntryModel? = nil, batch: BatchPurchase? = nil, batchKey: UUID? = nil,
         onCollected: ((JSONValue) -> Void)? = nil, onSaved: @escaping (String) -> Void) {
        self.ledger = ledger
        self.catalog = catalog
        self.covers = covers
        self.reauthorize = reauthorize
        self.onSaved = onSaved
        self.reserve = reserve
        self.batch = batch; self.batchKey = batchKey; self.onCollected = onCollected
        let modules = EntryModules(Modules(ledger.tables.modules ?? .object([])))
        fromCatalog = prefilledModel != nil
        let model = prefilledModel ?? RecordEntryModel(catalog: catalog, modules: modules)
        model.withoutCatalog = ledger.isLocal
        if let reserve { model.applyPrefill(reserve.prefill) }
        if let batch {
            model.setCurrency(batch.currency); model.setDate(batch.date); model.setLocation(batch.location); model.setStatus(batch.status)
        }
        _model = State(initialValue: model)
        _initial = State(initialValue: model.draft)
    }

    var edited: Bool {
        fromCatalog || model.draft != initial || !model.queryText.isEmpty || !model.photos.isEmpty || photoImporting
    }

    var needs: [EntryNeed] {
        var needs = model.needs
        if photoImporting && !needs.contains(.photos) { needs.append(.photos) }
        guard coverEditing, !needs.contains(.cover) else { return needs }
        if let photos = needs.firstIndex(of: .photos) {
            return Array(needs[..<photos]) + [.cover, .photos]
        }
        return needs + [.cover]
    }

    var draftKey: String {
        if let batchKey { return "batch-entry/" + batchKey.uuidString }
        return switch reserve {
        case .wanted(let target): "wanted/\(target.personID)/\(target.id)"
        case .draft(let draft): "purchase/\(draft.id)"
        case nil: fromCatalog ? "catalog/" + identityOf(initial.releaseInfo) : "add"
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ObiList {
                Group {
                    if reserve != nil { Section { ReserveEntryBanner(context: reserve) }.obiBareRows() }
                    EntryPhotoSection(model: model, importing: $photoImporting, announced: $announced)
                    RecordLookupSection(model: model, catalog: catalog, covers: covers,
                                        requiresLogin: ledger.phase == .needsLogin, focus: $focus,
                                        announced: $announced, coverEditing: $coverEditing)
                    if model.showCopyCard {
                        EntryCopySection(model: model, focus: $focus, announced: $announced)
                            .entryTransition()
                    }
                    if model.modules.acquisition || model.modules.circulation {
                        EntryPurchaseSection(model: model, catalog: catalog, records: ledger.tables.records,
                                             focus: $focus, announced: $announced, batch: batch != nil)
                    }
                    EntryRemarks(model: model, focus: $focus)
                }
                .obiFormRows()
            }
            .obiFormCard()
            .id(recovery.generation)
            .environment(\.entryInputFocus, inputFocus)
            .disabled(saving)
            .scrollDismissesKeyboard(.interactively)
            .ledgerAnimation(value: model.showCopyCard)
            .safeAreaInset(edge: .bottom, spacing: 0) { footer(proxy) }
        }
        .navigationTitle("添加专辑")
        .navigationBarTitleDisplayMode(.inline)
        .obiEditPanel()
        .modifier(EntryRecoveryModifier(recovery: recovery, ledger: ledger, key: draftKey,
                                        model: model, value: EntryCheckpoint(model), dirty: edited, saving: saving))
        .task(id: recovery.ready && recovery.saved == nil) {
            if recovery.ready && recovery.saved == nil && recovery.generation == 0 && !recovery.closed { await reserve?.search(model) }
        }
        .reserveMatchDialog($reserveMatch, ledger: ledger, confirm: confirmReserve, cancel: finishSaving)
        .sheetGuard(edited || saving, ask: saving ? nil : { confirmDiscard = true })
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
        VStack(spacing: 0) {
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                if ledger.phase == .needsLogin {
                    ReserveEntryAuthorization(ledger: ledger, reauthorize: reauthorize).entryTransition()
                }
                NeedChipsBar(items: needs.map { NeedChip(key: $0.key, label: $0.label) }) { key in
                    if let need = EntryNeed(rawValue: key) { go(to: need, proxy: proxy) }
                }
                if let queueError {
                    Label(queueError, systemImage: "exclamationmark.circle").obiType(.control).foregroundStyle(ObiInk.red)
                        .contentTransition(.opacity).entryTransition()
                }
            }
            .padding(.horizontal, 16)
            DrawerBar {
                Button("取消") { if edited { confirmDiscard = true } else { abandon() } }
                    .confirmationDialog("放弃这次录入？", isPresented: $confirmDiscard, titleVisibility: .visible) {
                        Button("保存草稿并退出") {
                            recovery.finish(EntryCheckpoint(model)) { model.cancelSearch(); dismiss() }
                        }.disabled(batch != nil || photoImporting || model.photos.contains { $0.state == .processing })
                        Button("放弃录入", role: .destructive) { ObiHaptics.press(); abandon() }
                        Button("继续录入", role: .cancel) {}
                    }
                Button(saving ? "正在保存…" : batch != nil ? "加入本批" : "保存并入库") {
                    queueError = nil
                    if let first = needs.first { go(to: first, proxy: proxy) }
                    else { submit() }
                }
                .contentTransition(.opacity)
                .buttonStyle(DrawerButton(primary: needs.isEmpty))
            }
        }
        .background(ObiInk.panel).disabled(saving)
        .ledgerAnimation(value: saving)
        .ledgerAnimation(value: needs)
        .ledgerAnimation(value: queueError)
        .ledgerAnimation(value: ledger.phase == .needsLogin)
    }
}
