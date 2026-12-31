// 已确认版本卡：摘要、封面区和更正资料，对照 web/src/forms/record/{CoverPanel,useCoverSearch,ReleaseDetails}。
import ObiCore
import ObiEntry
import PhotosUI
import SwiftUI

struct EntryCoverPanel<Fix: View>: View {
    let model: RecordEntryModel
    let catalog: CatalogService
    let covers: CoverLoader?
    @Binding var editing: Bool
    /// 有内容时状态行多一个「更正资料」。
    var canFix = false
    @ViewBuilder let fix: () -> Fix

    @State private var library = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var ways = false
    @FocusState private var urlFocused: Bool
    @State private var urlOpen = false
    @State private var url = ""
    /// 查找只是列候选、不改草稿，所以不记进挡保存的 editing。
    @State private var searching = false
    @State private var fixing = false
    @State private var candidates: [CoverChoice] = []
    @State private var status: String?
    @State private var fault = 0
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var busy: Bool { model.coverBusy || editing || searching }
    private var caption: String { status ?? (model.coverStatus.whenFilled ?? "还没有封面") }
    private var draft: RecordDraft { model.draft }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            EntryConfirmedHead(model: model, covers: covers, changeCover: toggleCover, fixing: canFix ? fixing : nil) {
                animate { fixing.toggle() }
            }
            EntryReleaseFacts(info: draft.releaseInfo, copy: true)
            if busy || choosing { barStatus.entryTransition() }
            if !candidates.isEmpty {
                EntryCoverGrid(candidates: candidates, busy: busy) { start(.download($0)) }.entryTransition()
            }
            if choosing && !busy { wayRow.entryTransition() }
            if urlOpen { urlRow.entryTransition() }
            if canFix && fixing {
                VStack(spacing: 0) { Rectangle().fill(ObiInk.line).frame(height: 1); fix() }.entryTransition()
            }
        }
        .padding(14).obiPanel(16, fill: ObiInk.track)
        .photosPicker(isPresented: $library, selection: $selectedPhoto, matching: .images, preferredItemEncoding: .current)
        .onChange(of: selectedPhoto) { if let image = selectedPhoto { start(.upload(image)); selectedPhoto = nil } }
        .onAppear {
            // 名称或艺人缺失时先展开，好让人补上。
            if canFix, model.originalRecord != nil, draft.title.whenFilled == nil || draft.artist.whenFilled == nil { fixing = true }
        }
        .sensoryFeedback(.error, trigger: fault)
        .onChange(of: model.coverWanted, initial: true) { if model.takeCoverRequest() { start(.search) } }
        .onChange(of: identityOf(draft.releaseInfo)) { candidates = []; status = nil; ways = false }
        .ledgerAnimation(value: ways)
        .ledgerAnimation(value: caption)
        .ledgerAnimation(value: busy)
        .ledgerAnimation(value: candidates)
        .ledgerAnimation(value: canFix)
    }

    /// 换封面的方式摆出来：点开了、有候选，或还没有封面。
    private var choosing: Bool { ways || !candidates.isEmpty || (draft.cover?.isEmpty ?? true) }

    private var barStatus: some View {
        HStack(spacing: 6) {
            if busy { ProgressView().controlSize(.small).accessibilityHidden(true).entryTransition() }
            Text(caption).obiType(.filter).foregroundStyle(busy ? ObiInk.text : ObiInk.muted).contentTransition(.opacity)
        }
    }

    private func toggleCover() {
        if ways || !candidates.isEmpty { dismissCover() }
        else {
            animate { ways = true }
            start(.search)
        }
    }

    private func dismissCover() {
        animate { ways = false; candidates = []; status = nil }
    }

    private var wayRow: some View {
        HStack(spacing: 8) {
            if candidates.isEmpty { Button("自动查找") { start(.search) } }
            Button("上传图片") { library = true }
            Button("从网址") { animate { urlOpen = true; urlFocused = true } }
            if !candidates.isEmpty {
                Button(draft.cover?.isEmpty ?? true ? "先不要封面" : "不换了", action: dismissCover)
            }
        }
        .buttonStyle(DrawerButton()).disabled(busy)
    }

    private var urlRow: some View {
        VStack(spacing: 8) {
            TextField("粘贴封面图片地址", text: $url).focused($urlFocused)
                .accessibilityLabel("封面图片地址").accessibilityHint("专辑页右键封面，复制图片地址")
                .keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
                .submitLabel(.done).onSubmit(useURL).entryBox()
            HStack(spacing: 8) {
                Button("取消") { animate { urlOpen = false; url = "" } }
                Button("使用", action: useURL).disabled(busy || url.whenFilled == nil)
            }
            .buttonStyle(DrawerButton())
        }
    }

    private func animate(_ change: () -> Void) { withAnimation(reduced ? nil : LedgerMotion.layout, change) }

    private func useURL() {
        guard url.whenFilled != nil else { return }
        defer { animate { url = ""; urlOpen = false } }
        let token = model.originalRecord != nil ? CoverImportURL.token(url) : url.whenFilled
        guard let token, let address = URL(string: token), address.scheme?.lowercased() == "https", address.host != nil else {
            status = "封面地址不受支持：请粘贴 Bandcamp / Deezer / iTunes 的图片地址"
            if model.originalRecord != nil { fault += 1 }
            return
        }
        start(.download(token))
    }
}

extension EntryCoverPanel where Fix == EmptyView {
    init(model: RecordEntryModel, catalog: CatalogService, covers: CoverLoader?, editing: Binding<Bool>) {
        self.init(model: model, catalog: catalog, covers: covers, editing: editing) { EmptyView() }
    }
}

private enum CoverWork: Equatable {
    case search, upload(PhotosPickerItem), download(String)
}

extension EntryCoverPanel {
    fileprivate func start(_ action: CoverWork) {
        guard !busy else { return }
        if action == .search { searching = true } else { editing = true }
        // 原生 Form 会卸载滚出视口的行，封面操作仍要阻止保存直到完成。
        Task { await finish(action) }
    }

    fileprivate func finish(_ action: CoverWork) async {
        let before = [draft.title, draft.artist, identityOf(draft.releaseInfo)]
        defer { if action == .search { searching = false } else { editing = false } }
        do {
            let result = try await run(action)
            guard !Task.isCancelled, before == [draft.title, draft.artist, identityOf(draft.releaseInfo)] else { return }
            switch result {
            case .chosen(let cover, let source, let message):
                model.setCover(cover, source: source)
                candidates = []
                ways = false
                status = message
            case .matches(let list, let message):
                candidates = list
                status = message
            }
        } catch {
            guard !Task.isCancelled else { return }
            status = error.localizedDescription
            if model.originalRecord != nil { fault += 1 }
        }
    }

    fileprivate func run(_ action: CoverWork) async throws -> CoverChange {
        switch action {
        case .search:
            status = "查找中…"
            return try await CoverChange.search(catalog: catalog, draft: draft, showOwnThumbnail: model.originalRecord != nil)
        case .download(let token):
            status = "下载中…"
            return try await CoverChange.download(catalog: catalog, token: token)
        case .upload(let item):
            status = "处理图片中…"
            return try await CoverChange.upload(item)
        }
    }
}
