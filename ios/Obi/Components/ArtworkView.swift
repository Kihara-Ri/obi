// 缩略图和占位符共享方形尺寸，图片加载完成后原位淡入。
import SwiftUI

struct ArtworkView: View {
    let source: ArtworkReference?
    let label: String
    let loader: CoverLoader?
    let lastSynced: Date?
    let side: CGFloat
    var radius: CGFloat = 8
    var fillSquare = false

    @State private var loaded: Loaded?

    private struct Loaded {
        let source: ArtworkReference
        let image: UIImage
    }

    private struct Request: Equatable {
        let source: ArtworkReference?
        let lastSynced: Date?
        let clientID: ObjectIdentifier?
    }

    var body: some View {
        let image = loaded?.source == source ? loaded?.image : (fillSquare ? source.flatMap { loader?.cachedImage(for: $0) } : nil)
        RoundedRectangle(cornerRadius: radius)
            .fill(.quaternary)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: fillSquare ? .fill : .fit)
                        .transition(.opacity)
                } else {
                    Image(systemName: "opticaldisc")
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
            }
            .frame(width: side, height: side)
            .clipShape(.rect(cornerRadius: radius))
            .accessibilityLabel(image == nil ? "\(label)，暂无图片" : label)
            .ledgerAnimation(value: image != nil)
            .task(id: Request(source: source, lastSynced: lastSynced, clientID: loader?.clientID)) {
                guard let source, let loader, loaded?.source != source else { return }
                if let image = try? await loader.image(for: source), !Task.isCancelled {
                    loaded = Loaded(source: source, image: image)
                }
            }
    }
}
