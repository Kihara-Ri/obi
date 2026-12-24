// 原生分页、缩放，右上角把原图存进相册或分享，对照 web/src/components/ui/{Lightbox,LightboxSlide,LightboxBar}.tsx。
import ObiNetwork
import ObiSync
import SwiftUI

struct CopyPhotoGallery: View {
    let originals: [ArtworkReference]
    let model: LedgerModel

    @Environment(\.dismiss) private var dismiss
    @State private var index: Int
    @State private var saver = PhotoSaver()
    @State private var files: [ArtworkReference: URL] = [:]

    init(originals: [ArtworkReference], index: Int, model: LedgerModel) {
        self.originals = originals
        self.model = model
        _index = State(initialValue: index)
    }

    var body: some View {
        NavigationStack {
            TabView(selection: $index) {
                ForEach(originals.indices, id: \.self) { page in
                    let reference = originals[page]
                    OriginalPhotoPage(reference: reference, number: page + 1, model: model,
                                      store: saver.photos, file: Binding(
                                        get: { files[reference] },
                                        set: { files[reference] = $0 }
                                      ))
                    .tag(page)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .sensoryFeedback(.selection, trigger: index)
            .background { Color.black.ignoresSafeArea() }
            .navigationTitle("\(index + 1) / \(originals.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                }
                if originals.indices.contains(index), let file = files[originals[index]] {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: file) { Label("分享原图", systemImage: "square.and.arrow.up") }
                    }
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                    ToolbarItem(placement: .topBarTrailing) {
                        PhotoSaveButton(label: "保存到相册", phase: saver.phase) {
                            saver.save([originals[index]], model: model)
                        }
                    }
                }
            }
            .ledgerAnimation(value: files)
            .photoSaving(saver)
        }
        .tint(.white)
        .environment(\.colorScheme, .dark)
    }
}

private struct OriginalPhotoPage: View {
    let reference: ArtworkReference
    let number: Int
    let model: LedgerModel
    let store: OriginalPhotos
    @Binding var file: URL?

    @State private var image: UIImage?
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        ZStack {
            if let image {
                ZoomableOriginalPhoto(image: image)
                    .accessibilityLabel("实物照片 \(number)")
                    .entryTransition()
            } else if let error {
                ContentUnavailableView {
                    Label("无法加载照片", systemImage: "photo")
                } description: {
                    Text(error)
                } actions: {
                    Button("重试") { attempt += 1 }
                }
                .entryTransition()
            } else {
                ProgressView("读取原图中…").entryTransition()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ledgerAnimation(value: image != nil)
        .ledgerAnimation(value: error)
        .sensoryFeedback(.error, trigger: error) { _, next in next != nil }
        .task(id: attempt) { await load() }
    }

    private func load() async {
        error = nil
        do {
            guard let client = model.apiClient else { throw APIError.requiresLogin }
            let url: URL
            if let file { url = file } else { url = try await store.fetch(reference, using: client) }
            let decoded = await Task.detached { UIImage(contentsOfFile: url.path) }.value
            try Task.checkCancellation()
            guard client === model.apiClient else { throw APIError.requiresLogin }
            guard let decoded else { throw APIError.invalidResponse }
            image = decoded
            file = url
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
