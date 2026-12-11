// 同源作品图片的限流缓存和局部淡入，对照 web/src/components/ArtistCatalog/WorkCover.tsx。
import ImageIO
import ObiNetwork
import SwiftUI

@MainActor
final class ArtistArtworkLoader {
    private let cache = NSCache<NSString, UIImage>()
    private let transport = ArtistArtworkTransport()
    private var missing: Set<String> = []
    private weak var client: APIClient?

    init() { cache.totalCostLimit = 24 * 1024 * 1024 }

    func retryMissing() { missing.removeAll() }

    func image(path: String, client: APIClient) async throws -> UIImage? {
        if self.client !== client {
            cache.removeAllObjects()
            missing.removeAll()
            self.client = client
        }
        if let cached = cache.object(forKey: path as NSString) { return cached }
        guard !missing.contains(path) else { return nil }
        do {
            guard let decoded = try await transport.thumbnail(path: path, client: client),
                  self.client === client else { return nil }
            try Task.checkCancellation()
            let image = UIImage(cgImage: decoded)
            cache.setObject(image, forKey: path as NSString, cost: decoded.bytesPerRow * decoded.height)
            return image
        } catch APIError.httpError(let response) where response.statusCode == 404 {
            if self.client === client { missing.insert(path) }
            return nil
        }
    }
}

private actor ArtistArtworkTransport {
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func thumbnail(path: String, client: APIClient) async throws -> CGImage? {
        if active < 2 { active += 1 }
        else { await withCheckedContinuation { waiters.append($0) } }
        defer {
            if waiters.isEmpty { active -= 1 }
            else { waiters.removeFirst().resume() }
        }
        try Task.checkCancellation()
        let response = try await client.get(path)
        try Task.checkCancellation()
        guard response.header("Content-Type")?.hasPrefix("image/") == true,
              let source = CGImageSourceCreateWithData(response.body as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 480,
        ] as CFDictionary)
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
                    Text(String(title.prefix(1))).font(.headline).foregroundStyle(.secondary).transition(.opacity)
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
                } else if let remotePath, let client = page.ledger.apiClient,
                          let image = try? await page.artwork.image(path: remotePath, client: client), !Task.isCancelled {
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
