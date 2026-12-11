// 验证授权图片仅访问账本路径，图片失败不会清除或轮换账户令牌。
import Foundation
import ObiNetwork
import Testing
@testable import Obi

@Test func acceptsOnlyLedgerArtworkPaths() {
    #expect(ArtworkReference.cover("/api/cover/0123456789abcdef.webp").request?.path == "/api/cover/0123456789abcdef.webp")
    #expect(ArtworkReference.cover("https://obi.example.com/api/cover/0123456789abcdef.jpg").request == nil)
    #expect(ArtworkReference.cover("/api/cover/../0123456789abcdef.jpg").request == nil)
    #expect(ArtworkReference.cover("/api/cover/0123456789abcdef.jpg?other=1").request == nil)

    let reference = ArtworkReference.photo(recordID: String(repeating: "a", count: 32), index: 2, revision: 7)
    #expect(reference.request?.query == [URLQueryItem(name: "photoRevision", value: "7")])
    #expect(ArtworkReference.photo(recordID: "bad", index: 0, revision: 0).request == nil)
}

@Test func artworkBorrowsAccessWithoutOwningRenewal() throws {
    let source = InMemoryTokenStore()
    let origin = try #require(URL(string: "https://obi.example.com"))
    let saved = OAuthTokens(accessToken: "sample-access", refreshToken: "sample-renewal",
                            expiresAt: .distantFuture, clientID: "sample-client")
    source.save(saved, for: origin)
    let borrowing = ArtworkAccessTokens(source: source, clientID: saved.clientID)

    let borrowed = try #require(try borrowing.load(for: origin))
    #expect(borrowed.accessToken == saved.accessToken)
    #expect(borrowed.refreshToken == nil)
    try borrowing.delete(for: origin)
    #expect(source.load(for: origin) == saved)
    let otherClient = ArtworkAccessTokens(source: source, clientID: "other-client")
    #expect(try otherClient.load(for: origin) == nil)
}
