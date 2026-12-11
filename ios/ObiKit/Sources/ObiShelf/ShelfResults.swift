// 汇总、排序和分组取自服务器副本，对照 web/src/{core/shelf-records.ts,pages/ShelfResults.tsx,pages/ShelfSummary.tsx}。
import Foundation
import ObiCore

public struct ShelfTotals: Equatable, Sendable {
    public let count: Int
    public let knownCost: Decimal?
    public let missingCostCount: Int

    init(_ records: [Record], acquisition: Bool) {
        count = records.count
        let costs = acquisition ? records.compactMap { $0.cost?.decimal } : []
        knownCost = costs.isEmpty ? nil : costs.reduce(Decimal.zero, +)
        missingCostCount = acquisition ? records.count - costs.count : 0
    }

    public var formattedCost: String {
        guard var knownCost else { return "—" }
        return Money(NSDecimalString(&knownCost, Locale(identifier: "en_US_POSIX")))?.formatted(as: .cny) ?? "—"
    }
}

public struct ShelfSection: Identifiable, Equatable, Sendable {
    public enum ID: Hashable, Sendable { case flat, month(String), artist(String) }

    public let id: ID
    public let records: [Record]
    public let totals: ShelfTotals

    public var title: String? {
        switch id {
        case .flat: nil
        case .artist(let name): name
        case .month(let month):
            if month.count == 7, let year = Int(month.prefix(4)), let month = Int(month.suffix(2)), (1...12).contains(month) {
                "\(year)年\(month)月"
            } else { "日期未知" }
        }
    }
}

public struct ShelfResults: Equatable, Sendable {
    public let totals: ShelfTotals
    public let reviewCount: Int
    public let listedCount: Int
    public let unlistedCount: Int
    public let filter: ShelfFilter
    public let sections: [ShelfSection]
    public var records: [Record] { sections.flatMap(\.records) }

    public init(_ records: [Record], query: String = "", medium: ShelfMedium = .all, filter: ShelfFilter = .all,
                sort: ShelfSort = .recentPurchase, acquisition: Bool = true, trading: Bool = true, trash: Bool = false) {
        let all = records.filter(medium.includes)
        totals = ShelfTotals(all, acquisition: acquisition && !trash)
        reviewCount = all.count(where: ShelfFilter.needsReview)
        let active = trash ? ShelfFilter.all : filter.effective(trading: trading)
        self.filter = active
        let sort = sort.effective(acquisition: acquisition, listed: active == .listed)
        let search = ShelfSearch(query, includeCatalogCodes: !trash)
        let reversed = sort == .recentEntry || sort.byPurchase && search.isEmpty
        let source = reversed ? Array(all.reversed()) : all
        let hits = source.compactMap { record in search.score(record).map { (record, $0) } }
        listedCount = hits.count { $0.0.listed == true }
        unlistedCount = hits.count - listedCount
        let matches = hits.filter { active.includes($0.0) }
        let ranked = search.isEmpty || sort == .recentEntry ? matches : matches.sorted { $0.1 > $1.1 }
        let rankedRecords = ranked.map(\.0)
        let sorted = Self.sorted(rankedRecords, by: sort, searching: !search.isEmpty)
        sections = Self.group(sorted, by: sort, searching: !search.isEmpty, acquisition: acquisition)
    }

    private static func sorted(_ records: [Record], by sort: ShelfSort, searching: Bool) -> [Record] {
        if sort.byListing {
            return records.sorted {
                Self.before($0.listingOrder, $1.listingOrder,
                            ascending: sort == .oldestListing)
            }
        }
        guard !searching else { return records }
        switch sort {
        case .recentPurchase, .oldestPurchase:
            return records.sorted {
                Self.before(Self.day($0), Self.day($1), ascending: sort == .oldestPurchase)
            }
        case .cost:
            return records.sorted { Self.before($0.cost?.decimal, $1.cost?.decimal, ascending: false) }
        case .artist:
            return records.sorted { Self.artistBefore($0.artist ?? "", $1.artist ?? "") }
        default: return records
        }
    }

    private static func before<T: Comparable>(_ first: T?, _ second: T?, ascending: Bool) -> Bool {
        guard let first else { return false }
        guard let second else { return true }
        return ascending ? first < second : first > second
    }

    private static func day(_ record: Record) -> String? {
        guard let date = record.date, !date.isEmpty else { return nil }
        return String(date.prefix(10))
    }

    private static func artistBefore(_ a: String, _ b: String) -> Bool {
        a.localizedCompare(b) == .orderedAscending
    }

    private static func group(_ records: [Record], by sort: ShelfSort, searching: Bool,
                              acquisition: Bool) -> [ShelfSection] {
        if records.isEmpty { return [] }
        func section(_ id: ShelfSection.ID, _ rows: [Record]) -> ShelfSection {
            ShelfSection(id: id, records: rows, totals: ShelfTotals(rows, acquisition: acquisition))
        }
        if !searching, sort.byPurchase {
            var months: [String] = []
            var grouped: [String: [Record]] = [:]
            for record in records {
                let month = String((record.date ?? "").prefix(7))
                if grouped[month] == nil { months.append(month) }
                grouped[month, default: []].append(record)
            }
            return months.map { section(.month($0), grouped[$0, default: []]) }
        }
        if !searching, sort == .artist {
            let byDate = records.sorted { ($0.date ?? "") > ($1.date ?? "") }
            let artists = Dictionary(grouping: byDate) { record in
                record.artist.flatMap { $0.isEmpty ? nil : $0 } ?? "未知艺人"
            }
            return artists.keys.sorted(by: artistBefore).map { section(.artist($0), artists[$0, default: []]) }
        }
        return [section(.flat, records)]
    }
}
