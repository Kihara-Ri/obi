// 校验同源账本图片的路径和照片版本。
import Foundation

enum ArtworkReference: Hashable {
    case cover(String)
    case photo(recordID: String, index: Int, revision: Int)

    var request: (path: String, query: [URLQueryItem])? {
        switch self {
        case .cover(let path):
            guard Self.isCover(path) else { return nil }
            return (path, [])
        case .photo(let id, let index, let revision):
            guard id.utf8.count == 32, id.utf8.allSatisfy(Self.isHex), index >= 0, revision >= 0 else { return nil }
            return ("/api/photo/\(id)/\(index)", [.init(name: "photoRevision", value: String(revision))])
        }
    }

    // 滚动时每张封面都会校验，不用正则。
    private static func isCover(_ path: String) -> Bool {
        let prefix = "/api/cover/"
        guard path.hasPrefix(prefix) else { return false }
        let name = path.utf8.dropFirst(prefix.utf8.count)
        return name.prefix(16).count == 16 && name.prefix(16).allSatisfy(isHex)
            && [".jpg", ".png", ".webp"].contains { name.dropFirst(16).elementsEqual($0.utf8) }
    }

    private static func isHex(_ byte: UInt8) -> Bool {
        (0x30...0x39).contains(byte) || (0x61...0x66).contains(byte)
    }
}
