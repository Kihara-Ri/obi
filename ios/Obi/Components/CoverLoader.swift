// 经同源 APIClient 读取封面和实物照片，封面分账户落盘，实物照片仅保留内存缩略图。
import ImageIO
import ObiNetwork
import ObiSync
import UIKit

@MainActor
final class CoverLoader {
    let disk: ArtworkDisk
    private(set) weak var ledger: LedgerModel?
    private let service = ArtworkService()
    private let cache = NSCache<NSURL, UIImage>()

    init(ledger: LedgerModel) {
        self.ledger = ledger
        let account = ledger.account
        disk = ArtworkDisk(account: (account?.origin.absoluteString ?? "") + "|" + (account?.clientID ?? ""))
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    var clientID: ObjectIdentifier? { ledger?.apiClient.map(ObjectIdentifier.init) }

    func clear() async {
        cache.removeAllObjects()
        await disk.clear()
    }

    func cachedArtwork(_ source: String) -> UIImage? {
        guard ledger?.apiClient != nil, let key = URL(string: source) else { return nil }
        return cache.object(forKey: key as NSURL)
    }

    func artwork(_ source: String) async throws -> UIImage? {
        if let image = cachedArtwork(source) { return image }
        guard let client = ledger?.apiClient, let key = URL(string: source),
              let data = try await bytes(source, client: client),
              let thumbnail = await service.decode(data, size: source.hasSuffix("front-250") ? 250 : 500),
              ledger?.apiClient === client else { return nil }
        try Task.checkCancellation()
        let image = UIImage(cgImage: thumbnail)
        cache.setObject(image, forKey: key as NSURL, cost: thumbnail.bytesPerRow * thumbnail.height)
        return image
    }

    func original(_ reference: ArtworkReference) async throws -> UIImage? {
        guard let client = ledger?.apiClient, let request = reference.request else { return nil }
        if case .cover(let source) = reference {
            guard let data = try await bytes(source, client: client), ledger?.apiClient === client else { return nil }
            return UIImage(data: data)
        }
        let response = try await client.get(request.path, query: request.query)
        try Task.checkCancellation()
        guard ledger?.apiClient === client, response.header("Content-Type")?.hasPrefix("image/") == true
        else { return nil }
        return UIImage(data: response.body)
    }

    // 切换库存布局时，已显示的封面沿用当前账本内存缓存，首帧不先画占位符。
    func cachedImage(for reference: ArtworkReference) -> UIImage? {
        guard ledger?.apiClient != nil, let request = reference.request,
              let key = URLComponents(path: request.path, query: request.query).url as NSURL? else { return nil }
        return cache.object(forKey: key)
    }

    func image(for reference: ArtworkReference) async throws -> UIImage? {
        if case .cover(let source) = reference, source.hasPrefix("https://") { return try await artwork(source) }
        guard let client = ledger?.apiClient, let request = reference.request,
              let key = URLComponents(path: request.path, query: request.query).url as NSURL?
        else { return nil }
        if let image = cache.object(forKey: key) { return image }
        #if DEBUG && targetEnvironment(simulator)
        // 隔离模拟器：只按已校验的原文件名查找 preview_samples.py 固定样本，不替换其他版次。
        if ProcessInfo.processInfo.arguments.contains("-ObiPreviewSamples"),
           let host = ledger?.account?.origin.host(), ["localhost", "127.0.0.1"].contains(host),
           case .cover = reference {
            let url = URL.cachesDirectory.appending(path: "ObiSampleCovers").appending(path: key.lastPathComponent ?? "")
            if let image = UIImage(contentsOfFile: url.path()) {
                cache.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height * 4))
                return image
            }
        }
        #endif

        if case .cover(let source) = reference { return try await artwork(source) }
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
        return decode(response.body, size: 480)
    }

    func decode(_ data: Data, size: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: size,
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
