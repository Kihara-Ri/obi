// 同一专辑的多张副本共用「我喜欢」。编号一经分配不变，改名不换专辑。对照 storage.py 的 _album_catalog。
// 作品关联要联网核对，本机只按专辑名和艺人归并，连接后由服务器重新整理。
import Foundation
import ObiCore

extension LocalStore {
    private static func identity(_ row: LocalRow) -> String {
        ["artist", "title"].map { key in
            var text = row.text(key).precomposedStringWithCompatibilityMapping.stripped
            if text.hasPrefix("["), text.hasSuffix("]"), text.count(where: { $0 == "[" }) == 1 {
                text = String(text.dropFirst().dropLast())
            }
            return text.split(whereSeparator: \.isWhitespace).joined(separator: " ").folded
        }.joined(separator: "\u{1f}")
    }

    @discardableResult
    func reconcileAlbums() throws -> (entities: LocalRow, links: LocalRow, records: [LocalRow]) {
        let records = try rows(.records)
        let oldEntities = LocalRow(try meta("album-entities-v1")) ?? [:], oldLinks = LocalRow(try meta("album-copy-links-v1")) ?? [:]
        // 库存多时逐项查找有序成员太慢，这里用字典整理后一次写回。
        var albums = Dictionary(oldEntities.members.compactMap { item in LocalRow(item.value).map { (item.key, $0) } }) { $1 }
        var order = oldEntities.members.map(\.key)
        let known = Dictionary(oldLinks.members.compactMap { item in item.value.stringValue.map { (item.key, $0) } }) { $1 }
        var byName: [String: String] = [:]
        for id in order where !(albums[id]?["musicBrainzReleaseGroupId"]).truthy {
            if let album = albums[id] { byName[Self.identity(album)] = byName[Self.identity(album)] ?? id }
        }
        var links: [(String, String)] = [], copies: [String: [LocalRow]] = [:]
        for row in records {
            let name = Self.identity(row)
            let album: String
            if let id = known[row.id], albums[id] != nil { album = id }
            else if let id = byName[name] { album = id }
            else {
                album = newID()
                albums[album] = ["id": .string(album), "title": row["title"]!, "artist": row["artist"]!,
                                 "musicBrainzReleaseGroupId": .null, "liked": .bool(false), "createdAt": .string(stamp)]
                order.append(album)
                byName[name] = album
            }
            links.append((row.id, album))
            copies[album, default: []].append(row)
        }
        for (id, rows) in copies where Set(rows.map(Self.identity)).count == 1 {
            albums[id]?["title"] = rows[0]["title"]
            albums[id]?["artist"] = rows[0]["artist"]
        }
        let entities = LocalRow(order.compactMap { id in albums[id].map { JSONMember(id, $0.json) } })
        let membership = LocalRow(links.map { JSONMember($0.0, .string($0.1)) })
        if entities != oldEntities { try setMeta("album-entities-v1", entities.json) }
        if membership != oldLinks { try setMeta("album-copy-links-v1", membership.json) }
        return (entities, membership, records)
    }

    func setFavorite(_ body: LocalRow) throws -> JSONValue {
        try ensure(body.keys == ["recordId", "liked"], "专辑喜好请求格式不正确")
        guard let id = body["recordId"]?.stringValue, id.isRecordID else { throw LocalRuleError.invalid("专辑记录编号无效") }
        guard let liked = body["liked"]?.boolValue else { throw LocalRuleError.invalid("我喜欢只能是开或关") }
        var (entities, links, _) = try reconcileAlbums()
        guard let albumID = links[id]?.stringValue, var album = LocalRow(entities[albumID]) else { throw LocalRuleError.missing }
        if album["liked"] != .bool(liked) {
            album["liked"] = .bool(liked)
            entities[albumID] = album.json
            try setMeta("album-entities-v1", entities.json)
            try audit("设置专辑喜欢状态", ["recordId": .string(id), "albumId": .string(albumID), "liked": .bool(liked)])
        }
        return try favorites()
    }

    func favorites() throws -> JSONValue {
        let (entities, links, records) = try reconcileAlbums()
        let liked = Set(entities.members.filter { $0.value["liked"] == .bool(true) }.map(\.key))
        let album = Dictionary(links.members.map { ($0.key, $0.value.stringValue ?? "") }) { $1 }
        var dates: [String: String] = [:]
        for row in records {
            guard let id = album[row.id], LocalDay.isValid(row.text("date")) else { continue }
            dates[id] = min(dates[id] ?? row.text("date"), row.text("date"))
        }
        return LocalRow(dictionaryLiteral:
            ("albums", entities.json), ("recordAlbumIds", links.json),
            ("favorites", .object(links.members.filter { liked.contains($0.value.stringValue ?? "") }.map { JSONMember($0.key, .bool(true)) })),
            ("collectedAt", .object(links.members.compactMap { item in
                dates[item.value.stringValue ?? ""].map { JSONMember(item.key, .string($0)) }
            }))).json
    }
}
