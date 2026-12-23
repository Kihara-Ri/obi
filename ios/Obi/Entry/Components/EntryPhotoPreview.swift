// 与网页 PhotoEntry 共用的空位轮廓、固定相机格和点按预览。
import ObiCore
import ObiEntry
import SwiftUI

struct PhotoOutline: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 10)
            .strokeBorder(.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
    }
}

struct PhotoAddTile: View {
    let side: CGFloat
    let empty: Bool

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "camera").obiType(.page)
            Text(empty ? "添加照片" : "添加").obiType(.caption).contentTransition(.opacity)
        }
        .foregroundStyle(.secondary)
        .frame(width: side, height: side)
        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 10))
        .overlay { PhotoOutline() }
        .contentShape(Rectangle())
    }
}

struct EntryPhotoPreview: View {
    let tile: PhotoTile
    let photo: EntryPhoto?
    let record: Record?
    let covers: CoverLoader?
    @Environment(\.dismiss) private var dismiss
    @State private var original: UIImage?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if case .complete(let image) = tile.state {
                ZoomableOriginalPhoto(image: original ?? image)
            }
            Button("关闭", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly).buttonStyle(.bordered).tint(.white).padding()
        }
        .task {
            switch photo?.state {
            case .ready(let bytes): original = UIImage(data: bytes)
            case .existing(let index):
                guard let id = record?.id else { return }
                original = try? await covers?.original(.photo(recordID: id, index: index,
                                                             revision: record?.photoRevision ?? 0))
            default: break
            }
        }
    }
}
