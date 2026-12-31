// 解析专辑级喜欢状态与排队写入，对照 web/src/components/LikeHeart/useAlbumFavorite.ts。
import Foundation
import ObiCore

struct CopyFavoriteState: Codable, Equatable {
    var favorites: [String: Bool]
    var collectedAt: [String: String]?
    var albumIDs: [String: String]

    init?(_ json: JSONValue) {
        guard let favorites = json["favorites"]?.objectMembers else { return nil }
        self.favorites = Dictionary(favorites.compactMap { member in
            member.value.boolValue.map { (member.key, $0) }
        }, uniquingKeysWith: { _, value in value })
        collectedAt = Dictionary((json["collectedAt"]?.objectMembers ?? []).compactMap { member in
            member.value.stringValue.map { (member.key, $0) }
        }, uniquingKeysWith: { _, value in value })
        albumIDs = Dictionary((json["recordAlbumIds"]?.objectMembers ?? []).compactMap { member in
            member.value.stringValue.map { (member.key, $0) }
        }, uniquingKeysWith: { _, value in value })
    }

    func includes(_ source: String, copy: String) -> Bool {
        source == copy || (albumIDs[source] != nil && albumIDs[source] == albumIDs[copy])
    }

    static func intent(path: String, body: Data) -> (recordID: String, liked: Bool)? {
        intent(path: path, fields: path == "/api/album-favorites" ? try? JSONValue(data: body) : nil)
    }

    static func intent(path: String, fields json: JSONValue?) -> (recordID: String, liked: Bool)? {
        guard path == "/api/album-favorites", let json,
              let id = json["recordId"]?.stringValue, let liked = json["liked"]?.boolValue else { return nil }
        return (id, liked)
    }
}
