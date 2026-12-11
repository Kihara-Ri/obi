// 收藏摘要、目录排序与精确关联口径，对照 web/src/forms/ArtistDrawer.tsx 与 core/work-ownership.ts。
import Foundation
import ObiCore

public struct ArtistCollection: Equatable, Sendable {
    public let copies: [ArtistCopy]
    public let holding: Int
    public let shipping: Int
    public let sold: Int

    public init(name: String, snapshot: LedgerSnapshot) {
        copies = snapshot.records.lazy.map(Record.init).compactMap { record in
            guard record.artist?.utf8.elementsEqual(name.utf8) == true, record.status != .trash,
                  let id = record.id else { return nil }
            return ArtistCopy(id: id, record: record)
        }
        holding = copies.count { [.domestic, .overseas, .transit].contains($0.record.status) }
        shipping = copies.count { $0.record.status == .shipping }
        sold = copies.count { $0.record.status == .sold }
    }

    public var coverPaths: [String] {
        var seen: Set<String> = []
        return copies.compactMap(\.record.cover).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

public struct ArtistCopy: Equatable, Identifiable, Sendable {
    public let id: String
    public let record: Record
    public var title: String { record.title ?? "" }
}

public enum ArtistCategory: String, CaseIterable, Sendable {
    case album, ep, single, live, compilation, other

    public var label: String {
        switch self {
        case .album: "专辑"
        case .ep: "EP"
        case .single: "单曲"
        case .live: "现场"
        case .compilation: "精选"
        case .other: "其他"
        }
    }
}

public enum ArtistWorkFilter: String, CaseIterable, Sendable {
    case all, owned, pending
}

public struct ArtistOwnership: Equatable, Sendable {
    public struct Linked: Equatable, Identifiable, Sendable {
        public let copy: ArtistCopy
        public let link: ArtistWorkLink
        public var id: String { copy.id }
    }

    public struct Suggestion: Equatable, Identifiable, Sendable {
        public let copy: ArtistCopy
        public let changed: Bool
        public let check: String
        public var id: String { copy.id }
    }

    public struct Work: Equatable, Sendable {
        public fileprivate(set) var copies: [Linked] = []
        public fileprivate(set) var pending: [Suggestion] = []
        public var wasOwned: Bool { !copies.isEmpty && copies.allSatisfy { $0.copy.record.status == .sold } }
    }

    public private(set) var byWork: [String: Work] = [:]
    public private(set) var unlinked: [ArtistCopy] = []
    public var ownedCount: Int { byWork.values.count { !$0.copies.isEmpty } }
    public var pendingCount: Int { byWork.values.count { !$0.pending.isEmpty } }

    public init(works: [ArtistWork], copies: [ArtistCopy], verification: ArtistReleaseChecks?, complete: Bool) {
        let known = Set(works.map(\.id))
        let titles = Dictionary(grouping: works) { ArtistCatalog.strictName($0.title) }
        for copy in copies {
            let link = verification?.link(for: copy.id)
            let workID = link?.workID.flatMap { known.contains($0) ? $0 : nil }
            if let link, link.isExact {
                if let workID { byWork[workID, default: Work()].copies.append(Linked(copy: copy, link: link)) }
                else if complete { unlinked.append(copy) }
                continue
            }

            unlinked.append(copy)
            let sameTitle = titles[ArtistCatalog.strictName(copy.title)] ?? []
            if let target = workID ?? (sameTitle.count == 1 ? sameTitle.first?.id : nil) {
                byWork[target, default: Work()].pending.append(Suggestion(
                    copy: copy, changed: workID != nil, check: verification?.check(for: copy.id) ?? "none"
                ))
            }
        }
    }

    public func forWork(_ id: String) -> Work { byWork[id] ?? Work() }

    public func filtered(_ works: [ArtistWork], by filter: ArtistWorkFilter, picking: Bool) -> [ArtistWork] {
        if picking || filter == .all { return works }
        return works.filter {
            let work = forWork($0.id)
            return filter == .owned ? !work.copies.isEmpty : !work.pending.isEmpty
        }
    }

    public func otherCopies(for id: String) -> [ArtistCopy] {
        let suggested = Set(forWork(id).pending.map(\.id))
        return unlinked.filter { !suggested.contains($0.id) }
    }
}

public enum ArtistCatalog {
    public static func strictName(_ value: String) -> String {
        value.precomposedStringWithCompatibilityMapping.lowercased()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public static func ordered(_ works: [ArtistWork]) -> [ArtistWork] {
        var seen: Set<String> = []
        return works.filter { seen.insert($0.id).inserted }.sorted {
            let lhs = $0.firstReleaseDate ?? "9999-12-31"
            let rhs = $1.firstReleaseDate ?? "9999-12-31"
            if lhs != rhs { return lhs < rhs }
            let titleOrder = $0.title.lowercased().compare($1.title.lowercased(), locale: Locale(identifier: "en"))
            if titleOrder != .orderedSame { return titleOrder == .orderedAscending }
            return $0.id < $1.id
        }
    }
}
