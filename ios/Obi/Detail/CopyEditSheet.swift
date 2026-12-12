// 复用 Entry 分区并把保存交给顺序队列，对照 web/src/forms/{RecordForm,RecordCorrectionForm,PurchaseForm}.tsx。
import ObiCore
import ObiEntry
import ObiNetwork
import ObiSync
import SwiftUI

struct CopyEditSheet: View {
    let route: CopyEditRoute
    let ledger: LedgerModel
    let covers: CoverLoader?
    let catalog: CatalogService
    let account: AccountInfo?

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: EntryAnchor?
    @AccessibilityFocusState private var announced: EntryAnchor?
    @State private var model: RecordEntryModel
    @State private var title: String
    @State private var catalogNumber: String
    @State private var coverEditing = false
    @State private var photoImporting = false
    @State private var saving = false
    @State private var confirmDiscard = false
    @State private var error: String?

    init(route: CopyEditRoute, ledger: LedgerModel, covers: CoverLoader?) {
        self.route = route
        self.ledger = ledger
        self.covers = covers
        account = ledger.account
        let catalog = entryCatalog(ledger: ledger)
        self.catalog = catalog
        let modules = EntryModules(Modules(ledger.snapshot.modules ?? .object([])))
        _model = State(initialValue: RecordEntryModel(record: route.record, catalog: catalog, modules: modules))
        _title = State(initialValue: route.record.title ?? "")
        _catalogNumber = State(initialValue: route.record.releaseInfo?.catalogNumber ?? "")
    }

    private var record: Record { route.record }
    private var needs: [EntryNeed] {
        switch route.kind {
        case .metadata, .cover:
            var required = model.metadataEditNeeds
            if coverEditing && !required.contains(.cover) { required.append(.cover) }
            if photoImporting && !required.contains(.photos) { required.append(.photos) }
            return required
        case .purchase: return purchaseNeeds(model.draft)
        case .correction: return []
        }
    }

    private var edited: Bool {
        switch route.kind {
        case .metadata, .cover: RecordChanges.metadataDirty(record: record, draft: model.draft, photos: model.photos)
        case .correction: RecordChanges.correctionDirty(record: record, title: title, catalogNumber: catalogNumber)
        case .purchase: RecordChanges.purchaseDirty(record: record, draft: model.draft)
        }
    }

    private var busy: Bool {
        saving || coverEditing || photoImporting || model.busy || model.isSearching
            || model.coverBusy || model.photos.contains { $0.state == .processing }
    }

    private var dirty: Bool {
        edited || coverEditing || photoImporting || model.photos.contains { $0.state == .processing } || model.isSearching
    }

    var body: some View {
        if route.kind == .correction && route.rejected == nil { form.presentationDetents([.medium, .large]) }
        else { form }
    }

    private var form: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form { fields }
                    .safeAreaInset(edge: .bottom) {
                        NeedChipsBar(items: needs.map { NeedChip(key: $0.key, label: $0.label) }) { key in
                            if let need = EntryNeed(rawValue: key) { reveal(need, proxy: proxy) }
                        }
                        .padding(.horizontal)
                        .background(.bar)
                        .ledgerAnimation(value: needs)
                    }
                    .disabled(saving)
                    .scrollDismissesKeyboard(.interactively)
                    .navigationTitle(route.kind.rawValue)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { if dirty { confirmDiscard = true } else { close() } }
                                .disabled(saving)
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button(saving ? "正在保存…" : route.kind.saveLabel) {
                                if let need = needs.first, route.kind != .cover { reveal(need, proxy: proxy) }
                                else { submit() }
                            }
                            .contentTransition(.opacity)
                            .disabled(!CopyEditKind.canSave(edited: edited, busy: busy))
                            .ledgerAnimation(value: saving)
                        }
                    }
            }
        }
        .interactiveDismissDisabled(dirty || saving)
        .confirmationDialog(CopyEditKind.discardPrompt, isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("放弃修改", role: .destructive, action: close)
            Button("取消", role: .cancel) {}
        }
        .sensoryFeedback(.error, trigger: error) { _, next in next != nil }
        .alert("操作失败", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    @ViewBuilder private var fields: some View {
        if let rejected = route.rejected { RejectedEditComparison(operation: rejected, record: record) }
        switch route.kind {
        case .metadata:
            EntryPhotoSection(model: model, importing: $photoImporting, announced: $announced, covers: covers)
            RecordLookupSection(model: model, catalog: catalog, covers: covers,
                                requiresLogin: ledger.phase == .needsLogin, focus: $focus,
                                announced: $announced, coverEditing: $coverEditing,
                                reportEditError: { error = $0 })
            EntryCopySection(model: model, focus: $focus, announced: $announced)
            EntryRemarks(model: model, focus: $focus)
        case .correction:
            Section("专辑名") {
                TextField("专辑名", text: $title).accessibilityLabel("专辑名").autocorrectionDisabled()
            }
            Section("唱片编号") {
                TextField("唱片编号", text: $catalogNumber).accessibilityLabel("唱片编号").autocorrectionDisabled()
            }
        case .purchase:
            EntryPurchaseSection(model: model, catalog: catalog, records: ledger.snapshot.records,
                                 focus: $focus, announced: $announced)
            if let postage = CopyDetailPresentation.internationalPostage(record: record, shipments: ledger.snapshot.shipments) {
                Text(postage).font(.footnote).foregroundStyle(.secondary)
                    .contentTransition(.opacity).entryTransition().ledgerAnimation(value: postage)
            }
        case .cover:
            EntryCoverPanel(model: model, catalog: catalog, covers: covers, editing: $coverEditing)
                .id(EntryAnchor.cover)
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func reveal(_ need: EntryNeed, proxy: ScrollViewProxy) {
        let anchor = EntryAnchor(need)
        withAnimation(reduceMotion ? nil : LedgerMotion.layout, completionCriteria: .removed) {
            proxy.scrollTo(anchor, anchor: .center)
        } completion: {
            announced = anchor
            if anchor.acceptsInputFocus { focus = anchor }
        }
    }

    private func submit() {
        guard CopyEditKind.canSave(edited: edited, busy: busy) else { return }
        focus = nil
        saving = true
        Task {
            defer { saving = false }
            do {
                guard account == ledger.account else { throw APIError.requiresLogin }
                let request = try makeRequest()
                if let original = route.rejected {
                    guard request.path == original.path else { throw APIError.invalidAPIPath }
                    try await ledger.redoRecordEdit(original, body: request.body, summary: request.summary)
                } else {
                    try await ledger.enqueue(path: request.path, body: request.body, summary: request.summary)
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                close()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func makeRequest() throws -> RecordChange {
        switch route.kind {
        case .metadata, .cover: try RecordChanges.metadata(record: record, draft: model.draft, photos: model.photos)
        case .correction: try RecordChanges.correction(record: record, title: title, catalogNumber: catalogNumber)
        case .purchase: try RecordChanges.purchase(record: record, draft: model.draft)
        }
    }

    private func close() {
        model.cancelSearch()
        dismiss()
    }
}
