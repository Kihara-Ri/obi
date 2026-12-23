// 同源作品图片的限流缓存和局部淡入，对照 web/src/components/ArtistCatalog/WorkCover.tsx。
import ImageIO
import ObiNetwork
import SwiftUI

@MainActor
final class ArtistArtworkLoader {
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func image(path: String, covers: CoverLoader) async throws -> UIImage? {
        if active < 2 { active += 1 }
        else { await withCheckedContinuation { waiters.append($0) } }
        defer {
            if waiters.isEmpty { active -= 1 }
            else { waiters.removeFirst().resume() }
        }
        try Task.checkCancellation()
        return try await covers.artwork(path)
    }
}

struct ArtistArtworkView: View {
    let title: String
    let localPath: String?
    let remotePath: String?
    let page: ArtistPageState
    let side: CGFloat
    var onMissing: (() -> Void)?

    @State private var loaded: Loaded?

    private struct Loaded {
        let key: Key
        let image: UIImage
    }

    var body: some View {
        let key = Key(local: localPath, remote: remotePath, client: page.ledger.apiClient.map(ObjectIdentifier.init),
                      refresh: page.refreshRequest)
        Color.clear
            .overlay {
                if let loaded {
                    Image(uiImage: loaded.image).resizable().scaledToFill().id(loaded.key).transition(.opacity)
                } else {
                    Text(String(title.prefix(1))).obiType(.body, .semibold).foregroundStyle(.secondary).transition(.opacity)
                }
            }
            .frame(width: side, height: side)
            .background(.quaternary)
            .clipShape(.rect(cornerRadius: 8))
            .accessibilityHidden(true)
            .ledgerAnimation(value: loaded?.key)
            .task(id: key) {
                if let localPath, let image = try? await page.covers?.image(for: .cover(localPath)), !Task.isCancelled {
                    loaded = Loaded(key: key, image: image)
                } else if let remotePath, let covers = page.covers,
                          let image = try? await page.artwork.image(path: remotePath, covers: covers), !Task.isCancelled {
                    loaded = Loaded(key: key, image: image)
                } else if !Task.isCancelled {
                    loaded = nil
                    onMissing?()
                }
            }
    }

    private struct Key: Hashable {
        let local: String?
        let remote: String?
        let client: ObjectIdentifier?
        let refresh: Int
    }
}
