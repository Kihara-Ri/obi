// 编辑或添加实物照片，对照 web/src/forms/PhotoSlots.tsx。
import ImageIO
import ObiEntry
import SwiftUI
import UIKit

struct EntryPhotoSection: View {
    let model: RecordEntryModel
    @Binding var importing: Bool
    let announced: AccessibilityFocusState<EntryAnchor?>.Binding

    var covers: CoverLoader? = nil

    @State private var preview: PhotoTile?
    @State private var thumbnails: [UUID: UIImage] = [:]
    @State private var unreadable: Set<UUID> = []

    private struct ThumbnailRequest: Equatable {
        let photos: [EntryPhoto]
        let client: ObjectIdentifier?
    }

    var body: some View {
        Section { content }.obiBareRows()
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("实物照片").obiType(.body, .semibold).accessibilityFocused(announced, equals: .photos)
                Spacer()
                Text(status).obiType(.caption).monospacedDigit().foregroundStyle(ObiInk.muted).contentTransition(.opacity)
            }
            .ledgerAnimation(value: status)
            PhotoStrip(photos: model.photos.map(tile), onAdd: model.addPhotos, onRemove: model.removePhoto,
                       onMove: move, onImporting: { importing = $0 }, preview: { id in
                if let photo = model.photos.first(where: { $0.id == id }), thumbnails[id] != nil {
                    preview = tile(photo)
                }
            })
            if failures != 0 {
                Button("重试上传 \(failures) 张", action: model.retryFailedPhotos)
                    .buttonStyle(ObiActionStyle(primary: false))
                    .entryTransition()
            }
        }
        .id(EntryAnchor.photos)
        .fullScreenCover(item: $preview) { tile in
            EntryPhotoPreview(tile: tile, photo: model.photos.first { $0.id == tile.id },
                              record: model.originalRecord, covers: covers)
        }
        .ledgerAnimation(value: failures)
        .task(id: ThumbnailRequest(photos: model.photos, client: covers?.clientID)) { await loadThumbnails() }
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
        case .existing:
            thumbnails[photo.id].map(PhotoTile.State.complete)
                ?? (unreadable.contains(photo.id) ? .failed("暂不可读") : .processing)
        case .failed(let reason): .failed(reason)
        }
        return PhotoTile(id: photo.id, state: state)
    }

    private func loadThumbnails() async {
        let photos = model.photos
        thumbnails = thumbnails.filter { id, _ in photos.contains { $0.id == id } }
        unreadable.formIntersection(photos.map(\.id))
        for photo in photos {
            guard thumbnails[photo.id] == nil else { continue }
            let image: UIImage?
            switch photo.state {
            case .ready(let bytes):
                image = await Task.detached { Self.thumbnail(bytes) }.value.map { UIImage(cgImage: $0) }
            case .existing(let index):
                guard let record = model.originalRecord, let id = record.id else { continue }
                let reference = ArtworkReference.photo(recordID: id, index: index, revision: record.photoRevision ?? 0)
                image = try? await covers?.image(for: reference)
            case .failed, .processing: continue
            }
            guard !Task.isCancelled else { return }
            thumbnails[photo.id] = image
            if image == nil { unreadable.insert(photo.id) } else { unreadable.remove(photo.id) }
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
