// 实物照片从原缩略图打开全屏，单张和批量分享入口对照 web/src/forms/DetailDrawer.tsx 和 PhotoDownload。
import ObiCore
import ObiSync
import SwiftUI

struct CopyDetailPhotos: View {
    let record: Record
    let model: LedgerModel
    let covers: CoverLoader?
    let trading: Bool

    @ScaledMetric(relativeTo: .body) private var side = 64.0
    @State private var gallery: Gallery?
    @State private var sharing: ShareSelection?

    private struct Gallery: Identifiable {
        var id: Int { index }
        let index: Int
        let originals: [ArtworkReference]
    }

    private struct ShareSelection: Identifiable {
        let id = UUID()
        let originals: [ArtworkReference]
    }

    var body: some View {
        let count = max(0, record.photoCount ?? 0)
        if let id = record.id, count > 0 {
            let originals = (0..<count).map {
                ArtworkReference.photo(recordID: id, index: $0, revision: record.photoRevision ?? 0)
            }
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
                                Button("保存 / 分享原图", systemImage: "square.and.arrow.up") {
                                    sharing = ShareSelection(originals: [original])
                                }
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                if CopyDetailPresentation.allowsPhotoBatch(record, trading: trading) {
                    Button("保存全部实物照片", systemImage: "arrow.down.to.line") {
                        sharing = ShareSelection(originals: originals)
                    }
                    .labelStyle(.iconOnly).buttonStyle(.bordered).tint(ObiInk.muted)
                    .entryTransition()
                }
            }
            .ledgerAnimation(value: originals)
            .ledgerAnimation(value: trading)
            .fullScreenCover(item: $gallery) { selection in
                CopyPhotoGallery(originals: selection.originals, index: selection.index, model: model)
            }
            .sheet(item: $sharing) { selection in
                NavigationStack {
                    OriginalPhotoShare(originals: selection.originals, model: model)
                }
            }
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
