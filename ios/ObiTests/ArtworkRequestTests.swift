// 验证图片请求只使用受支持的同源账本路径。
import Foundation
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
