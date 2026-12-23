// 已确认摘要和封面更换，对照 web/src/forms/record/{CoverPanel,useCoverSearch}。
import ObiCore
import ObiEntry
import PhotosUI
import SwiftUI

struct EntryCoverPanel: View {
    let model: RecordEntryModel
    let catalog: CatalogService
    let covers: CoverLoader?
    @Binding var editing: Bool

    @State private var library = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var urlOpen = false
    @State private var url = ""
    @State private var expanded = false
    @State private var candidates: [CoverChoice] = []
    @State private var status: String?
    @State private var fault = 0

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var thumbSide = 76.0

    private var busy: Bool { model.coverBusy || editing }
    private var caption: String { status ?? (model.coverStatus.whenFilled ?? "还没有封面") }
    private var draft: RecordDraft { model.draft }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            summary
            HStack {
                if busy { ProgressView().accessibilityHidden(true).entryTransition() }
                Text(caption).obiType(.control).foregroundStyle(.secondary).contentTransition(.opacity)
                Spacer()
                Menu("换封面") {
                    Button("自动查找") { start(.search) }
                    Button("上传图片") { library = true }
                    Button("从网址") { urlOpen = true }
                }
                .disabled(busy)
            }
            if candidates.count > 1 {
                DisclosureGroup(expanded ? "收起候选" : "\(candidates.count) 张候选，点开选择", isExpanded: $expanded) {
                    candidateRows.entryTransition()
                }
                .entryTransition()
            } else if !candidates.isEmpty {
                candidateRows.entryTransition()
            }
        }
        .padding(14)
        .background(DrawerPalette.surface, in: .rect(cornerRadius: 16))
        .photosPicker(isPresented: $library, selection: $selectedPhoto, matching: .images, preferredItemEncoding: .current)
        .onChange(of: selectedPhoto) { if let image = selectedPhoto { start(.upload(image)); selectedPhoto = nil } }
        .alert("从网址", isPresented: $urlOpen) {
            TextField("粘贴封面图片地址（专辑页右键封面 → 复制图片地址）", text: $url)
                .accessibilityLabel("封面图片地址")
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("使用") { useURL() }.disabled(url.whenFilled == nil)
            Button("取消", role: .cancel) { url = "" }
        }
        .sensoryFeedback(.error, trigger: fault)
        .ledgerAnimation(value: caption)
        .ledgerAnimation(value: busy)
        .ledgerAnimation(value: candidates)
        .ledgerAnimation(value: expanded)
    }

    private var summary: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(alignment: .top))
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                if let inline = inlineCover {
                    Image(uiImage: inline).resizable().scaledToFit()
                        .frame(width: thumbSide, height: thumbSide)
                        .accessibilityLabel("封面").entryTransition()
                } else {
                    ArtworkView(source: draft.cover.map(ArtworkReference.cover), label: "封面",
                                loader: covers, lastSynced: nil, side: thumbSide).entryTransition()
                }
                if let origin = coverOrigin { Text(origin).obiType(.caption).foregroundStyle(.secondary) }
            }
            VStack(alignment: .leading, spacing: 4) {
                EntryReleaseSummary(title: draft.title, artist: draft.artist, info: draft.releaseInfo, physical: true)
                if let url = model.selectedReleaseURL {
                    entrySourceLink((sourceName(draft.releaseInfo), url)).obiType(.control)
                } else if let kind = model.entryKind {
                    Text(kind.label).obiType(.control).foregroundStyle(.secondary)
                }
            }
        }
        .ledgerAnimation(value: draft.cover)
    }

    private var inlineCover: UIImage? {
        let prefix = "data:image/jpeg;base64,"
        guard let cover = draft.cover, cover.hasPrefix(prefix),
              let data = Data(base64Encoded: String(cover.dropFirst(prefix.count))) else { return nil }
        return UIImage(data: data)
    }

    private var coverOrigin: String? {
        let provider = draft.coverSource?["provider"]?.stringValue ?? ""
        if provider == "upload" { return "上传" }
        if provider.localizedCaseInsensitiveContains("iTunes") { return "iTunes" }
        if provider.contains("此版本") { return "此版本" }
        if provider.contains("Cover Art Archive") { return "同专辑" }
        if provider.contains("Deezer") || provider.contains("Bandcamp") { return "资料库" }
        return nil
    }

    private var candidateRows: some View {
        ForEach(candidates) { cover in
            Button { start(.download(cover.id)) } label: {
                HStack {
                    EntryThumbnail(url: cover.thumbnail, side: thumbSide)
                    VStack(alignment: .leading) {
                        Text(cover.title)
                        Text(cover.subtitle).obiType(.control).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("使用")
                }
            }
            .buttonStyle(.borderless)
            .disabled(busy)
        }
    }

    private func useURL() {
        defer { url = "" }
        let token = model.originalRecord != nil ? CoverImportURL.token(url) : url.whenFilled
        guard let token, let address = URL(string: token), address.scheme?.lowercased() == "https", address.host != nil else {
            status = "封面地址不受支持：请粘贴 Bandcamp / Deezer / iTunes 的图片地址"
            if model.originalRecord != nil { fault += 1 }
            return
        }
        start(.download(token))
    }
}

extension EntryCoverPanel {
    fileprivate enum CoverWork: Equatable {
        case search, upload(PhotosPickerItem), download(String)
    }

    fileprivate func start(_ action: CoverWork) {
        guard !busy else { return }
        editing = true
        // 原生 Form 会卸载滚出视口的行，封面操作仍要阻止保存直到完成。
        Task { await finish(action) }
    }

    fileprivate func finish(_ action: CoverWork) async {
        let before = [draft.title, draft.artist, identityOf(draft.releaseInfo)]
        defer { editing = false }
        do {
            let result = try await run(action)
            guard !Task.isCancelled, before == [draft.title, draft.artist, identityOf(draft.releaseInfo)] else { return }
            switch result {
            case .chosen(let cover, let source, let message):
                model.setCover(cover, source: source)
                candidates = []
                status = message
            case .matches(let list, let message):
                candidates = list
                expanded = false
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
