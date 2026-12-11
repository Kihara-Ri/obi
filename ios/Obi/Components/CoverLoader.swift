// 经同源 APIClient 读取封面和实物照片，只在当前账户的内存缓存中留缩略图。
import ImageIO
import ObiNetwork
import ObiSync
import UIKit

@MainActor
final class CoverLoader {
    private weak var ledger: LedgerModel?
    private let service = ArtworkService()
    private let cache = NSCache<NSURL, UIImage>()

    init(ledger: LedgerModel) {
        self.ledger = ledger
        cache.totalCostLimit = 24 * 1024 * 1024
    }

    var clientID: ObjectIdentifier? { ledger?.apiClient.map(ObjectIdentifier.init) }

    func image(for reference: ArtworkReference) async throws -> UIImage? {
        guard let client = ledger?.apiClient, let request = reference.request,
              let key = URLComponents(path: request.path, query: request.query).url as NSURL?
        else { return nil }
        if let image = cache.object(forKey: key) { return image }

        guard let thumbnail = try await service.thumbnail(client: client, path: request.path, query: request.query),
              ledger?.apiClient === client else { return nil }
        try Task.checkCancellation()
        let image = UIImage(cgImage: thumbnail)
        cache.setObject(image, forKey: key, cost: thumbnail.bytesPerRow * thumbnail.height)
        return image
    }
}

private actor ArtworkService {
    func thumbnail(client: APIClient, path: String, query: [URLQueryItem]) async throws -> CGImage? {
        try Task.checkCancellation()
        let response = try await client.get(path, query: query)
        guard response.header("Content-Type")?.hasPrefix("image/") == true else { throw APIError.invalidResponse }
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(response.body as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 480,
        ] as CFDictionary)
    }
}

private extension URLComponents {
    init(path: String, query: [URLQueryItem]) {
        self.init()
        self.path = path
        if !query.isEmpty { queryItems = query }
    }
}
