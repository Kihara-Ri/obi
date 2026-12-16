// 复用 Entry 分区并把保存交给顺序队列，对照 web/src/forms/{RecordForm,RecordCorrectionForm,PurchaseForm}.tsx。
import ObiCore
import ObiEntry
import ObiNetwork
import ObiSync
import SwiftUI

struct CopyEditView: View {
    let route: CopyEditRoute
    let ledger: LedgerModel
    let covers: CoverLoader?
    let catalog: CatalogService
    let account: AccountInfo?

    @Environment(\.dismiss) var dismiss
    @FocusState var focus: EntryAnchor?
    @AccessibilityFocusState var announced: EntryAnchor?
    @State var model: RecordEntryModel
    @State var title: String
    @State var catalogNumber: String
    @State var coverEditing = false
    @State var photoImporting = false
    @State var recovery = EntryRecovery()
    @State var saving = false
    @State var confirmDiscard = false
    @State var error: String?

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
    var record: Record { route.record }
    var needs: [EntryNeed] {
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
    var edited: Bool {
        switch route.kind {
        case .metadata, .cover: RecordChanges.metadataDirty(record: record, draft: model.draft, photos: model.photos)
        case .correction: RecordChanges.correctionDirty(record: record, title: title, catalogNumber: catalogNumber)
        case .purchase: RecordChanges.purchaseDirty(record: record, draft: model.draft)
        }
    }
    var busy: Bool {
        saving || coverEditing || photoImporting || model.busy || model.isSearching
            || model.coverBusy || model.photos.contains { $0.state == .processing }
    }
    var dirty: Bool {
        edited || coverEditing || photoImporting || model.photos.contains { $0.state == .processing } || model.isSearching
    }

    var checkpoint: EntryCheckpoint { EntryCheckpoint(model, title: title, number: catalogNumber) }
    var draftKey: String {
        "edit/\(route.kind.id)/\(route.rejected?.id.uuidString ?? "-")/\(record.id ?? "")"
    }

    var body: some View {
        ScrollViewReader { proxy in
            List { fields }.id(recovery.generation)
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, 36)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 0) {
                        Divider()
                        NeedChipsBar(items: needs.map { NeedChip(key: $0.key, label: $0.label) }) { key in
                            if let need = EntryNeed(rawValue: key) { reveal(need, proxy: proxy) }
                        }
                        .padding(.horizontal)
                        DrawerBar {
                            Button("取消", action: cancel)
                            Button(saving ? "正在保存…" : route.kind.saveLabel) {
                                if let need = needs.first, route.kind != .cover { reveal(need, proxy: proxy) }
                                else { submit() }
                            }
                            .buttonStyle(DrawerButton(primary: true))
                            .contentTransition(.opacity)
                            .disabled(!CopyEditKind.canSave(edited: edited, busy: busy))
                            .ledgerAnimation(value: saving)
                        }
                    }.background(.background).ledgerAnimation(value: needs)
                }
                .disabled(saving)
                .scrollDismissesKeyboard(.interactively)
        }
        .modifier(EntryRecoveryModifier(recovery: recovery, ledger: ledger, key: draftKey,
                                        model: model, value: checkpoint, dirty: dirty, saving: saving) { saved in
            title = saved.title
            catalogNumber = saved.number
        })
        .navigationTitle(route.kind.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(dirty || saving)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if dirty || saving {
                ToolbarItem(placement: .topBarLeading) {
                    Button("返回", systemImage: "chevron.backward", action: cancel).disabled(saving)
                }
            }
        }
        .confirmationDialog(CopyEditKind.discardPrompt, isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("保存草稿并退出") {
                recovery.finish(checkpoint) { model.cancelSearch(); dismiss() }
            }.disabled(busy)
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

    @ViewBuilder var fields: some View {
        if let rejected = route.rejected {
            RejectedEditComparison(operation: rejected, record: record)
            RejectedPhotos(operation: rejected, model: model)
        }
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

    @Environment(\.accessibilityReduceMotion) var reduceMotion

    private func reveal(_ need: EntryNeed, proxy: ScrollViewProxy) {
        let anchor = EntryAnchor(need)
        withAnimation(reduceMotion ? nil : LedgerMotion.layout, completionCriteria: .removed) {
            proxy.scrollTo(anchor, anchor: .center)
        } completion: {
            announced = anchor
            if anchor.acceptsInputFocus { focus = anchor }
        }
    }

}
