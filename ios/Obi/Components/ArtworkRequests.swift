// 校验同源账本图片的路径和照片版本。
import Foundation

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
