// 将压缩中的照片槽和 JPEG 缩略图接到原生实物照片条。
import ImageIO
import ObiEntry
import SwiftUI
import UIKit

struct EntryPhotoSection: View {
    let model: RecordEntryModel
    @Binding var importing: Bool
    let announced: AccessibilityFocusState<EntryAnchor?>.Binding

    @State private var thumbnails: [UUID: UIImage] = [:]

    var body: some View {
        Section {
            PhotoStrip(photos: model.photos.map(tile), onAdd: model.addPhotos, onRemove: model.removePhoto,
                       onMove: move, onImporting: { importing = $0 })
                .id(EntryAnchor.photos)
            if failures != 0 {
                Button("重试上传 \(failures) 张", action: model.retryFailedPhotos)
                    .buttonStyle(.borderless)
                    .entryTransition()
            }
        } header: {
            HStack {
                Text("实物照片").accessibilityFocused(announced, equals: .photos)
                Spacer()
                Text(status).contentTransition(.opacity)
            }
            .ledgerAnimation(value: status)
        }
        .ledgerAnimation(value: failures)
        .task(id: model.photos) { await loadThumbnails() }
        .alert("实物照片", isPresented: Binding(
            get: { !model.notice.isEmpty }, set: { if !$0 { model.clearNotice() } }
        )) {
            Button("好", role: .cancel, action: model.clearNotice)
        } message: {
            Text(model.notice)
        }
    }

    private var status: String {
        if importing || model.photos.contains(where: { $0.state == .processing }) { return "处理照片中" }
        return failures == 0 ? "\(model.photos.count) / 9" : "\(failures) 张未上传"
    }

    private var failures: Int {
        model.photos.filter { if case .failed = $0.state { true } else { false } }.count
    }

    private func move(_ from: Int, _ to: Int) {
        guard model.photos.indices.contains(from) else { return }
        model.movePhoto(model.photos[from].id, to: to)
    }

    private func tile(_ photo: EntryPhoto) -> PhotoTile {
        let state: PhotoTile.State = switch photo.state {
        case .processing: .processing
        case .ready:
            thumbnails[photo.id].map(PhotoTile.State.complete) ?? .processing
        case .failed(let reason): .failed(reason)
        }
        return PhotoTile(id: photo.id, state: state)
    }

    private func loadThumbnails() async {
        let photos = model.photos
        thumbnails = thumbnails.filter { id, _ in photos.contains { $0.id == id } }
        for photo in photos {
            guard case .ready(let bytes) = photo.state, thumbnails[photo.id] == nil else { continue }
            let image = await Task.detached { Self.thumbnail(bytes) }.value
            guard !Task.isCancelled else { return }
            thumbnails[photo.id] = image.map { UIImage(cgImage: $0) }
        }
    }

    private nonisolated static func thumbnail(_ bytes: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 320,
        ] as CFDictionary)
    }
}
