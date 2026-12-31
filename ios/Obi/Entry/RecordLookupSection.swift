// 发行版检索、候选和编辑扩展，对照 web/src/forms/record/ReleaseLookupSection.tsx。
import ObiEntry
import SwiftUI
struct RecordLookupSection: View {
    let model: RecordEntryModel
    let catalog: CatalogService
    let covers: CoverLoader?
    let requiresLogin: Bool
    let focus: FocusState<EntryAnchor?>.Binding
    let announced: AccessibilityFocusState<EntryAnchor?>.Binding
    @Binding var coverEditing: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var query = ""
    @State private var deliveredQuery = ""
    @State private var editor = EntryLookupEditor()
    @State private var scanner = false
    @State private var waitingForScan = false
    @State private var scanResult: String?
    @State private var returnToInput = false
    @State private var photoLookup = EntryPhotoLookup()
    private var checking: Bool { model.busy || model.verification == .pending }
    private var reference: Bool { model.phase == .entry && boundSource(model.draft.releaseInfo) != nil }
    private var showSummary: Bool {
        let draft = model.draft
        guard model.phase == .bound || model.phase == .entry else { return false }
        if model.originalRecord != nil { return true }
        return !checking && !draft.title.isEmpty
            && (!draft.artist.isEmpty || draft.releaseInfo["ndlBibId"]?.stringValue?.whenFilled != nil)
    }
    var body: some View {
        Section(formTitle: "专辑资料", bare: true) {
            head
            EntryLookupField(text: $query, editor: editor, placeholder: model.queryPlaceholder, checking: model.isSearching || checking,
                             focus: focus, announced: announced, submit: submit, scan: openScanner)
                .id(EntryAnchor.lookup)
            photoLookup.row(onPick: scan)
                .entryTransition()
            if requiresLogin {
                Label("需要重新登录", systemImage: "exclamationmark.circle").entryTransition()
            } else if model.isSearching {
                progress.entryTransition()
            } else if checking || !status.isEmpty {
                statusLine.entryTransition()
            }
            if !model.isSearching && !checking && (model.phase == .unavailable || model.canEnterManual || (model.canLeaveManual && model.originalRecord == nil)) {
                actions.entryTransition()
            }
            EntryResultRows(model: model)
            if model.phase == .choosing { EntryCandidates(model: model, catalog: catalog).entryTransition() }
            if showSummary {
                EntryCoverPanel(model: model, catalog: catalog, covers: covers, editing: $coverEditing,
                                canFix: boundSource(model.draft.releaseInfo) != nil) {
                    EntryReleaseEdits(model: model, focus: focus, announced: announced)
                }
                .accessibilityFocused(announced, equals: .cover)
                .id(EntryAnchor.cover)
                .entryTransition()
            }
        }
        .obiBareRows()
        .onAppear { if model.originalRecord != nil && deliveredQuery.isEmpty { replaceQuery(with: model.queryText) } }
        .onChange(of: query) { changeQuery(query); if query.isEmpty { inspectPhotos() } }
        .onChange(of: model.photos, initial: true) { inspectPhotos() }
        // 待确认买入由外层直接查询，把编号补到输入框，重试才有内容。
        .onChange(of: model.isSearching, initial: true) { _, searching in
            if searching, query.isEmpty, !editor.isComposing { replaceQuery(with: model.queryText) }
        }
        .onDisappear { photoLookup.cancel() }
        .ledgerAnimation(value: photoLookup.code)
        .ledgerAnimation(value: model.phase)
        .ledgerAnimation(value: model.flow.state)
        .ledgerAnimation(value: checking)
        .ledgerAnimation(value: showSummary)
        .ledgerAnimation(value: model.canEnterManual)
        .ledgerAnimation(value: requiresLogin)
        .sheet(isPresented: $scanner, onDismiss: afterScan) {
            BarcodeScanSheet(onScan: { scanResult = $0 }, onManualEntry: { returnToInput = true })
        }
        .onChange(of: focus.wrappedValue) { if focus.wrappedValue != nil { waitingForScan = false } }
        .onChange(of: model.flow.state) { _, state in
            if case .missed(.barcode, _) = state, model.mode == .catalog, query == deliveredQuery, !editor.isComposing {
                replaceQuery(with: "")
            }
        }
    }
    private var head: some View {
        HStack(spacing: 12) {
            Text("发行版").obiType(.control, .semibold).foregroundStyle(ObiInk.muted)
            Spacer(minLength: 0)
            if model.phase != .bound && model.phase != .entry {
                ObiSegments(values: LookupMedium.allCases, selection: Binding(get: { model.lookupMedium }, set: { value in
                    Task { await model.setLookupMedium(value) }
                }), height: 28) { Text($0.label) }
                    .frame(maxWidth: 210).disabled(model.isSearching)
                    .accessibilityElement(children: .contain).accessibilityLabel("检索介质")
                    .entryTransition()
            }
        }
        .frame(minHeight: 36)
    }
    private var progress: some View {
        VStack(alignment: .leading) {
            HStack {
                ProgressView().accessibilityHidden(true)
                Text(model.statusText.whenFilled ?? "正在查询 \(model.lookupSources.count) 个资料库")
                    .contentTransition(.opacity)
                Spacer()
                Button("取消", action: model.cancelSearch).buttonStyle(.borderless).foregroundStyle(ObiInk.muted)
            }
            .obiType(.control, .semibold)
            Text("查找：\(model.lookupSources.map(\.label).joined(separator: "、"))")
                .obiType(.caption).foregroundStyle(ObiInk.muted)
                .contentTransition(.opacity)
        }
        .padding(12).obiPanel(fill: ObiInk.track)
    }
    private var status: String {
        if checking { return model.message.whenFilled ?? "校验中…" }
        switch model.phase {
        case .bound: return model.message.whenFilled ?? "已确认"
        case .entry:
            return reference ? "作品已找到 · 实体版本待核对" : "手动录入 · \(model.entryKind?.label ?? "")"
        default: return model.statusText
        }
    }
    private var statusLine: some View {
        let linked = !checking && (model.phase == .bound || reference)
        let mark: EntryStatusLine.Mark = switch model.phase {
        case _ where checking: .checking
        case .bound: .bound
        case .entry: .entry
        case .choosing: .choosing
        default: .attention
        }
        return EntryStatusLine(mark: mark, status: status, source: linked
            ? model.selectedReleaseURL.map { (sourceName(model.draft.releaseInfo), $0) } : nil)
    }

    private var actions: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout {
            if model.phase == .unavailable { Button("重试", action: submit) }
            if model.canEnterManual {
                Button {
                    focus.wrappedValue = nil
                    model.enterManual(.pending)
                } label: {
                    HStack {
                        Text("手动录入")
                        Image(systemName: "chevron.right").accessibilityHidden(true)
                    }
                }
            }
            if model.canLeaveManual && model.originalRecord == nil { Button("改回查询", action: model.leaveManual) }
        }
        .buttonStyle(ObiActionStyle(primary: false))
    }

    private func changeQuery(_ value: String) {
        guard value != deliveredQuery else { return }
        deliveredQuery = value
        photoLookup.edited()
        model.changeQuery(value)
    }

    private func replaceQuery(with value: String) {
        // 扫码和条码未命中是显式切换。平时绝不能把规范化的 model.queryText 回灌给 TextField。
        deliveredQuery = value
        query = value
    }
    private func inspectPhotos() {
        guard query.isEmpty, !editor.isComposing else { return }
        photoLookup.start(model, isInputEmpty: { query.isEmpty && !editor.isComposing }, onScan: scan)
    }
    private func openScanner() {
        focus.wrappedValue = nil
        photoLookup.edited()
        scanner = true
    }
    private func scan(_ code: String) { replaceQuery(with: code); Task { await model.scanBarcode(code) } }
    private func submit() {
        guard !editor.isComposing else { return }
        // Return 与状态观察可能在同一轮交付。提交时先同步本地原文。
        changeQuery(query)
        guard !checking, !model.isSearching, query.whenFilled != nil else { return }
        Task { await model.lookup() }
    }
    private func afterScan() {
        defer { scanResult = nil; returnToInput = false }
        if let scanResult {
            replaceQuery(with: scanResult)
            waitingForScan = true
            Task {
                if case .none(_)? = await model.scanBarcode(scanResult), waitingForScan,
                   focus.wrappedValue == nil, model.mode == .catalog, !editor.isComposing { focus.wrappedValue = .lookup }
            }
        } else if returnToInput { focus.wrappedValue = .lookup }
    }
}
