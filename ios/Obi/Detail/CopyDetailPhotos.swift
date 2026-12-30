// 实物照片从原缩略图打开全屏。长按存单张，右侧按钮一次存全部，不经过中间面板，对照 web/src/forms/DetailDrawer.tsx 和 PhotoDownload。
import ObiCore
import ObiSync
import ObiShelf
import SwiftUI

struct CopyDetailPhotos: View {
    let record: Record
    let model: LedgerModel
    let covers: CoverLoader?

    @ScaledMetric(relativeTo: .body) private var side = 64.0
    @State private var gallery: Gallery?
    @State private var saver = PhotoSaver()

    private struct Gallery: Identifiable {
        var id: Int { index }
        let index: Int
        let originals: [ArtworkReference]
    }

    var body: some View {
        let source = StockLots.photoSource(for: record, among: model.tables.copies)
        let count = max(0, source.photoCount ?? 0)
        if let id = source.id, count > 0 {
            let originals = (0..<count).map {
                ArtworkReference.photo(recordID: id, index: $0, revision: source.photoRevision ?? 0)
            }
            VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                ScrollView(.horizontal) {
                    LazyHStack {
                        ForEach(originals.indices, id: \.self) { index in
                            let original = originals[index]
                            Button {
                                gallery = Gallery(index: index, originals: originals)
                            } label: {
                                CopyPhotoThumbnail(source: original, covers: covers,
                                                   lastSynced: model.lastSynced, side: side)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("查看实物照片 \(index + 1)")
                            .contextMenu {
                                Button("保存到相册", image: .webDownload) { saver.save([original], model: model) }
                                Button("分享原图", systemImage: "square.and.arrow.up") { saver.share([original], model: model) }
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                PhotoSaveButton(label: "保存全部实物照片到相册", phase: saver.phase, outlined: true) {
                    saver.save(originals, model: model)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("分享全部实物照片", systemImage: "square.and.arrow.up") { saver.share(originals, model: model) }
                }
            }
                if source.id != record.id {
                    Text("同款参考实拍（来自另一张副本）")
                        .obiType(.caption).foregroundStyle(ObiInk.muted).entryTransition()
                }
            }
            .ledgerAnimation(value: originals)
            .fullScreenCover(item: $gallery) { selection in
                CopyPhotoGallery(originals: selection.originals, index: selection.index, model: model)
            }
            .photoSaving(saver)
        }
    }
}

private struct CopyPhotoThumbnail: View {
    let source: ArtworkReference
    let covers: CoverLoader?
    let lastSynced: Date?
    let side: CGFloat

    @State private var result: Result?

    private struct Result {
        let source: ArtworkReference
        let state: PhotoTile.State
    }

    private struct Request: Equatable {
        let source: ArtworkReference
        let clientID: ObjectIdentifier?
        let lastSynced: Date?
    }

    var body: some View {
        let state = result?.source == source ? result?.state ?? .processing : .processing
        PhotoTileView(state: state, size: side)
            .accessibilityValue(state.accessibilityValue)
            .task(id: Request(source: source, clientID: covers?.clientID, lastSynced: lastSynced)) {
                if let result, result.source == source, case .complete = result.state { return }
                let image = try? await covers?.image(for: source)
                guard !Task.isCancelled else { return }
                result = Result(source: source, state: image.map(PhotoTile.State.complete) ?? .failed("暂不可读"))
            }
    }
}
