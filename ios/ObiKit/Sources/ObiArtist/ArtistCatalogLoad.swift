// 目录分页与旧目录保留，对照 web/src/forms/ArtistDrawer.tsx 的 runCatalog。
import Foundation

public struct ArtistCatalogProgress: Equatable, Sendable {
    public let loaded: Int
    public let total: Int?
    public let refreshing: Bool

    public var label: String {
        let action = refreshing ? "正在更新资料…" : "正在读取作品…"
        return "\(action) 已读取 \(loaded) / \(total.map(String.init) ?? "？") 项作品"
    }
}

struct ArtistCatalogRound {
    var offset = 0
    var id: String?
    var loaded = 0
    var works: [ArtistWork] = []

    mutating func accept(_ page: ArtistCatalogPage, identity: String) throws -> Int? {
        guard page.identityID == identity else { throw ArtistReadError.identityChanged }
        guard page.offset == offset else { throw ArtistReadError.invalidResponse }
        id = page.roundID ?? id
        loaded += page.returned
        if page.complete {
            works = ArtistCatalog.ordered(page.works)
            return nil
        }
        if let error = page.roundError { throw ArtistCatalogError.round(error) }
        guard let next = page.nextOffset, next > offset, id != nil else { throw ArtistReadError.incompleteCatalog }
        works = ArtistCatalog.ordered(works + page.works)
        return next
    }
}

enum ArtistCatalogError: LocalizedError {
    case round(String)
    var errorDescription: String? {
        switch self { case .round(let error): error }
    }
}
