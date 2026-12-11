// 查询预填后组装现有录入控件，对照 web/src/pages/LookupPage.tsx 与 forms/RecordForm.tsx。
import ObiCore
import ObiEntry
import ObiSync
import SwiftUI

struct LookupAddRecordView: View {
    let ledger: LedgerModel
    let catalog: CatalogService
    let covers: CoverLoader?
    let selection: LookupEntrySelection
    let onSaved: () -> Void

    @State private var entry: RecordEntryModel
    @State private var initialized = false
    @State private var photoImporting = false
    @State private var coverEditing = false
    @State private var saving = false
    @State private var confirmDiscard = false
    @State private var error: String?
    @State private var inputFocus: EntryInputFocus?
    @FocusState private var focus: EntryAnchor?
    @AccessibilityFocusState private var announced: EntryAnchor?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(ledger: LedgerModel, catalog: CatalogService, covers: CoverLoader?,
         selection: LookupEntrySelection, onSaved: @escaping () -> Void) {
        self.ledger = ledger
        self.catalog = catalog
        self.covers = covers
        self.selection = selection
        self.onSaved = onSaved
        let modules = EntryModules(Modules(ledger.snapshot.modules ?? .object([])))
        _entry = State(initialValue: RecordEntryModel(catalog: catalog, modules: modules))
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    if formReady {
                        EntryPhotoSection(model: entry, importing: $photoImporting, announced: $announced)
                        RecordLookupSection(model: entry, catalog: catalog, covers: covers,
                                            requiresLogin: ledger.phase == .needsLogin, focus: $focus,
                                            announced: $announced, coverEditing: $coverEditing)
                        if entry.showCopyCard {
                            EntryCopySection(model: entry, focus: $focus, announced: $announced).entryTransition()
                        }
                        if entry.modules.acquisition || entry.modules.circulation {
                            EntryPurchaseSection(model: entry, catalog: catalog, records: ledger.snapshot.records,
                                                 focus: $focus, announced: $announced)
                        }
                        EntryRemarks(model: entry, focus: $focus)
                    } else {
                        ProgressView("读取曲目与资料…").entryTransition()
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if formReady { footer(proxy).entryTransition() }
                }
                .disabled(saving)
                .environment(\.entryInputFocus, inputFocus)
                .scrollDismissesKeyboard(.interactively)
                .ledgerAnimation(value: formReady)
                .ledgerAnimation(value: entry.showCopyCard)
            }
            .navigationTitle("添加专辑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { confirmDiscard = true }.disabled(saving)
                }
            }
            .confirmationDialog("放弃这次录入？", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("放弃录入", role: .destructive) { entry.cancelSearch(); dismiss() }
                Button("继续录入", role: .cancel) {}
            }
        }
        .interactiveDismissDisabled()
        .task {
            guard !initialized else { return }
            await entry.prefillCatalogRelease(selection.candidate, details: selection.details, medium: selection.medium)
            if !Task.isCancelled { initialized = true }
        }
        .onDisappear { entry.cancelSearch() }
        .sensoryFeedback(.error, trigger: error) { _, next in next != nil }
    }

    private var formReady: Bool { initialized || entry.showCopyCard }

    private var needs: [EntryNeed] {
        var items = entry.needs
        if photoImporting && !items.contains(.photos) { items.append(.photos) }
        if coverEditing && !items.contains(.cover) { items.append(.cover) }
        return items
    }

    private func footer(_ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            NeedChipsBar(items: needs.map { NeedChip(key: $0.key, label: $0.label) }) { key in
                if let need = EntryNeed(rawValue: key) { go(to: need, proxy: proxy) }
            }
            .disabled(saving)
            if let error { Text(error).font(.footnote).entryTransition() }
            Button {
                if let need = needs.first { go(to: need, proxy: proxy) } else { save() }
            } label: {
                Text(saving ? "正在保存…" : "保存并入库").contentTransition(.opacity).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(needs.isEmpty ? .accentColor : .gray)
            .disabled(saving)
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(.bar)
        .ledgerAnimation(value: needs)
        .ledgerAnimation(value: saving)
        .ledgerAnimation(value: error)
    }

    private func go(to need: EntryNeed, proxy: ScrollViewProxy) {
        let anchor = EntryAnchor(need)
        inputFocus = nil
        if focus != anchor { focus = nil }
        withAnimation(reduceMotion ? nil : LedgerMotion.layout, completionCriteria: .removed) {
            proxy.scrollTo(anchor, anchor: .center)
        } completion: {
            announced = anchor
            guard anchor.acceptsInputFocus, need != .reading else { return }
            if anchor.receivesInputRequest { inputFocus = EntryInputFocus(id: UUID(), anchor: anchor) }
            else { focus = anchor }
        }
    }

    private func save() {
        guard !saving else { return }
        focus = nil
        do {
            let write = try entry.save()
            error = nil
            saving = true
            Task {
                defer { saving = false }
                do {
                    try await ledger.enqueue(path: write.path, body: write.body, summary: write.summary)
                    onSaved()
                    dismiss()
                } catch {
                    self.error = error.localizedDescription
                }
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
