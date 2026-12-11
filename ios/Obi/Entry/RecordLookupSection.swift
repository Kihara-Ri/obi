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
    var reportEditError: ((String) -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var query = ""
    @State private var deliveredQuery = ""
    @State private var editor = EntryLookupEditor()
    @State private var scanner = false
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
        Section("专辑资料") {
            if model.phase != .bound && model.phase != .entry {
                Picker("检索介质", selection: Binding(get: { model.lookupMedium }, set: { value in
                    Task { await model.setLookupMedium(value) }
                })) {
                    ForEach(LookupMedium.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(model.isSearching)
                .entryTransition()
            }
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
            if model.phase == .choosing {
                EntryCandidates(model: model, catalog: catalog).entryTransition()
            }
            if showSummary {
                EntryCoverPanel(model: model, catalog: catalog, covers: covers, editing: $coverEditing)
                    .accessibilityFocused(announced, equals: .cover)
                    .id(EntryAnchor.cover)
                    .entryTransition()
                if let reportEditError, boundSource(model.draft.releaseInfo) != nil {
                    EntryReleaseEdits(model: model, focus: focus, announced: announced,
                                      onError: reportEditError).entryTransition()
                }
            }
        }
        .onAppear { if model.originalRecord != nil && deliveredQuery.isEmpty { replaceQuery(with: model.queryText) } }
        .onChange(of: query) { changeQuery(query); if query.isEmpty { inspectPhotos() } }
        .onChange(of: model.photos, initial: true) { inspectPhotos() }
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
        .onChange(of: model.flow.state) { _, state in
            if case .missed(.barcode, _) = state, model.mode == .catalog, query == deliveredQuery, !editor.isComposing {
                replaceQuery(with: "")
            }
        }
    }

    private var progress: some View {
        VStack(alignment: .leading) {
            HStack {
                ProgressView().accessibilityHidden(true)
                Text(model.statusText.whenFilled ?? "正在查询 \(model.lookupSources.count) 个资料库")
                    .contentTransition(.opacity)
                Spacer()
                Button("取消", action: model.cancelSearch).buttonStyle(.borderless)
            }
            Text("查找：\(model.lookupSources.map(\.label).joined(separator: "、"))")
                .font(.footnote).foregroundStyle(.secondary)
                .contentTransition(.opacity)
        }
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
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if checking {
                ProgressView().accessibilityHidden(true)
            } else if model.phase != .choosing {
                let symbol = model.phase == .bound ? "checkmark.circle" : model.phase == .entry ? "pencil" : "exclamationmark.circle"
                Image(systemName: symbol).accessibilityHidden(true)
            }
            if !checking, (model.phase == .bound || reference), let url = model.selectedReleaseURL {
                let source = (sourceName(model.draft.releaseInfo), url)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) { Text(status + " ·"); entrySourceLink(source) }.fixedSize()
                    VStack(alignment: .leading) { Text(status); entrySourceLink(source) }
                }
            } else {
                Text(status)
            }
        }
        .contentTransition(.opacity)
        .ledgerAnimation(value: status)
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
        .buttonStyle(.bordered)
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

    private func scan(_ code: String) {
        replaceQuery(with: code)
        Task { await model.scanBarcode(code) }
    }
    private func submit() {
        guard !editor.isComposing else { return }
        // Return 与状态观察可能在同一轮交付。提交时先同步本地原文。
        changeQuery(query)
        guard !checking, !model.isSearching, query.whenFilled != nil else { return }
        Task { await model.lookup() }
    }
    private func afterScan() {
        defer { scanResult = nil; returnToInput = false }
        if let scanResult { scan(scanResult) }
        else if returnToInput { focus.wrappedValue = .lookup }
    }
}
