// 通过当前账本 Bearer 读取原图，交给系统分享，对照 web/src/components/ui/{LightboxBar,photoSave} 和 PhotoDownload。
import Foundation
import ObiNetwork
import ObiSync
import SwiftUI

actor OriginalPhotos {
    nonisolated let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    func fetch(_ reference: ArtworkReference, using client: APIClient) async throws -> URL {
        guard let request = reference.request else { throw APIError.invalidAPIPath }
        let reply = try await client.get(request.path, query: request.query)
        try Task.checkCancellation()
        let ext = switch reply.header("Content-Type")?.split(separator: ";").first {
        case "image/jpeg": "jpg"
        case "image/png": "png"
        case "image/webp": "webp"
        default: ""
        }
        guard !ext.isEmpty, !reply.body.isEmpty else { throw APIError.invalidResponse }
        let index: Int
        if case .photo(_, let position, _) = reference { index = position + 1 } else { index = 1 }
        let file = folder.appending(path: "实物照片 \(index).\(ext)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try reply.body.write(to: file, options: [.atomic, .completeFileProtection])
        return file
    }

    deinit { try? FileManager.default.removeItem(at: folder) }
}

struct OriginalPhotoShare: View {
    let originals: [ArtworkReference]
    let model: LedgerModel

    @Environment(\.dismiss) private var dismiss
    @State private var photos = OriginalPhotos()
    @State private var files: [URL] = []
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        ObiForm {
            if !files.isEmpty {
                ShareLink(items: files) {
                    Label(originals.count == 1 ? "保存 / 分享原图" : "保存全部实物照片", systemImage: "square.and.arrow.up")
                }
                .entryTransition()
            } else if let error {
                Text(error).entryTransition()
                Button("重试") { attempt += 1 }.entryTransition()
            } else {
                ProgressView("读取原图中…").entryTransition()
            }
        }
        .ledgerAnimation(value: files)
        .ledgerAnimation(value: error)
        .sensoryFeedback(.error, trigger: error) { _, next in next != nil }
        .navigationTitle("实物照片")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        .task(id: attempt) { await load() }
    }

    private func load() async {
        error = nil
        do {
            guard let client = model.apiClient else { throw APIError.requiresLogin }
            var result: [URL] = []
            for original in originals {
                result.append(try await photos.fetch(original, using: client))
                try Task.checkCancellation()
                guard client === model.apiClient else { throw APIError.requiresLogin }
            }
            files = result
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
