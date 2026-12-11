// 描述同源图片请求及只借用访问令牌的认证边界。
import Foundation
import ObiNetwork

enum ArtworkReference: Hashable {
    case cover(String)
    case photo(recordID: String, index: Int, revision: Int)

    var request: (path: String, query: [URLQueryItem])? {
        switch self {
        case .cover(let path):
            guard path.wholeMatch(of: #/\/api\/cover\/[0-9a-f]{16}\.(jpg|png|webp)/#) != nil else { return nil }
            return (path, [])
        case .photo(let id, let index, let revision):
            guard id.wholeMatch(of: /[0-9a-f]{32}/) != nil, index >= 0, revision >= 0 else { return nil }
            return ("/api/photo/\(id)/\(index)", [.init(name: "photoRevision", value: String(revision))])
        }
    }
}

// ObiSync 负责轮换凭据。图片请求只借用最新访问令牌，避免两个 provider 重放同一续期令牌。
struct ArtworkAccessTokens: TokenStore {
    let source: any TokenStore
    let clientID: String

    func load(for origin: URL) throws -> OAuthTokens? {
        guard let tokens = try source.load(for: origin), tokens.clientID == clientID else { return nil }
        return OAuthTokens(accessToken: tokens.accessToken, refreshToken: nil,
                           expiresAt: tokens.expiresAt, clientID: tokens.clientID)
    }

    func save(_ tokens: OAuthTokens, for origin: URL) throws {
        throw APIError.requiresLogin
    }

    func delete(for origin: URL) throws {
        // 隔离 TokenProvider 对失效访问令牌的删除，实际账户仍可正常续期。
    }
}
