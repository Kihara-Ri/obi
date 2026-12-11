// 经同源 APIClient 读取封面和实物照片，只在当前账户的内存缓存中留缩略图。
import ImageIO
import ObiNetwork
import ObiSync
import UIKit

@MainActor
final class CoverLoader {
    private let service: ArtworkService
    private let cache = NSCache<NSURL, UIImage>()

    init(account: AccountInfo, tokens: any TokenStore) {
        service = ArtworkService(account: account, tokens: tokens)
        cache.totalCostLimit = 24 * 1024 * 1024
    }

    func image(for reference: ArtworkReference) async throws -> UIImage? {
        guard let request = reference.request,
              let key = URLComponents(path: request.path, query: request.query).url as NSURL?
        else { return nil }
        if let image = cache.object(forKey: key) { return image }

        guard let thumbnail = try await service.thumbnail(path: request.path, query: request.query) else { return nil }
        try Task.checkCancellation()
        let image = UIImage(cgImage: thumbnail)
        cache.setObject(image, forKey: key, cost: thumbnail.bytesPerRow * thumbnail.height)
        return image
    }
}

private actor ArtworkService {
    private let account: AccountInfo
    private let tokens: any TokenStore
    private let session = URLSession(configuration: .ephemeral)
    private var client: APIClient?
    private var opening: Task<APIClient, any Error>?

    init(account: AccountInfo, tokens: any TokenStore) {
        self.account = account
        self.tokens = tokens
    }

    func thumbnail(path: String, query: [URLQueryItem]) async throws -> CGImage? {
        let client = try await getClient()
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

    private func getClient() async throws -> APIClient {
        if let client { return client }
        if let opening { return try await opening.value }

        let address = account.origin.absoluteString
        let store = ArtworkAccessTokens(source: tokens, clientID: account.clientID)
        let session = session
        let task = Task {
            let server = try await ServerDiscovery(session: session).discover(address)
            let provider = TokenProvider(server: server, store: store, session: session)
            return APIClient(tokenProvider: provider, session: session)
        }
        opening = task
        defer { opening = nil }
        let opened = try await task.value
        client = opened
        return opened
    }
}

private extension URLComponents {
    init(path: String, query: [URLQueryItem]) {
        self.init()
        self.path = path
        if !query.isEmpty { queryItems = query }
    }
}
