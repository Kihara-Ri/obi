// 委托匹配、艺人分组与选择副本，对照 web/src/core/reservations.ts 和 web/src/forms/Reserve{Found,Groups,ItemHead}.tsx。
import Foundation
import ObiCore

public protocol ReserveArtistEntry {
    var artist: String { get }
}

extension ReserveItem: ReserveArtistEntry {}

public struct ReserveArtistGroup<Item> {
    public let artist: String
    public var items: [Item]
    public var label: String {
        let name = artist.isEmpty ? "未写艺人" : artist
        return items.count > 1 ? "\(name) · \(items.count)" : name
    }
}

public enum ReserveRules {
    public static func normalized(_ value: String) -> String {
        let punctuation = "'’\"“”·・.,，。!！?？:：-–—_()（）[]【】"
        return value.precomposedStringWithCompatibilityMapping.lowercased().filter {
            !$0.isWhitespace && !punctuation.contains($0)
        }
    }

    public static func bareName(_ value: String) -> String {
        let name = value.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return name.hasPrefix("the ") ? String(name.dropFirst(4)) : name
    }

    public static func query(title: String, artist: String) -> String {
        [artist, title, "CD"].filter { !$0.isEmpty }.joined(separator: " ")
    }

    public static func match(in ledger: ReserveLedger, title: String, artist: String) -> ReserveTarget? {
        let name = normalized(title)
        let performer = normalized(artist)
        guard !name.isEmpty else { return nil }
        return ledger.targets.first {
            let item = $0.item
            return item.isUnlinked && normalized(item.title) == name
                && (item.artist.isEmpty || normalized(item.artist) == performer)
        }
    }

    public static func group<Item: ReserveArtistEntry>(_ items: [Item]) -> [ReserveArtistGroup<Item>] {
        var groups: [ReserveArtistGroup<Item>] = []
        var indexes: [String: Int] = [:]
        var unknown: [Item] = []
        for item in items {
            let key = bareName(item.artist)
            if key.isEmpty { unknown.append(item) }
            else if let index = indexes[key] { groups[index].items.append(item) }
            else {
                indexes[key] = groups.count
                groups.append(.init(artist: item.artist.trimmingCharacters(in: .whitespacesAndNewlines), items: [item]))
            }
        }
        if !unknown.isEmpty { groups.append(.init(artist: "", items: unknown)) }
        return groups
    }

    public static func stockMatches(in ledger: ReserveLedger, records: [Record], item: ReserveItem) -> [Record] {
        let linked = Set(ledger.targets.compactMap(\.item.recordID))
        let title = normalized(item.title)
        let artist = normalized(item.artist)
        func rank(_ record: Record) -> Int? {
            guard let id = record.id, !linked.contains(id), record.listed != true,
                  [.overseas, .domestic, .transit].contains(record.status) else { return nil }
            if id == item.lastRecordID { return 0 }
            let sameArtist = normalized(record.artist ?? "") == artist
            if !title.isEmpty && title == normalized(record.title ?? "") && (artist.isEmpty || sameArtist) { return 1 }
            return !artist.isEmpty && sameArtist ? 2 : nil
        }
        return records.compactMap { record in rank(record).map { ($0, record) } }.sorted { $0.0 < $1.0 }.map(\.1)
    }

    public static func preselectedCopy(in matches: [Record], item: ReserveItem) -> String? {
        guard let first = matches.first,
              first.id == item.lastRecordID || bareName(first.title ?? "") == bareName(item.title) else { return nil }
        return first.id
    }

    public static func workDate(_ input: String) -> String {
        String(input.dropFirst(5).prefix(5)).replacingOccurrences(of: "-", with: "/")
    }

    public static func canAssociate(_ record: Record, to target: ReserveTarget, in ledger: ReserveLedger) -> Bool {
        guard target.item.isUnlinked, let id = record.id, record.listed != true,
              [.overseas, .domestic, .transit].contains(record.status) else { return false }
        return !ledger.targets.contains { $0.item.recordID == id }
    }
}
