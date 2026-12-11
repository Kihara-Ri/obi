// 回收站副本、搜索和详情入口，对照 web/src/pages/{ShelfPage,settings/DataSettings}.tsx 与 web/src/core/shelf-records.ts。
import Foundation
import ObiCore

/// 设置与库存页使用的回收站只读列表。
public struct TrashReadModel: Sendable {
    /// 回收站沿用库存基础排序。
    public enum Sort: Hashable, Sendable {
        /// 最近买入。
        case recentPurchase
        /// 最早买入。
        case oldestPurchase
        /// 最近录入。
        case recentEntry
        /// 成本从高到低。
        case cost
        /// 按艺人。
        case artist

        public var label: String {
            switch self {
            case .recentPurchase: "最近买入"
            case .oldestPurchase: "最早买入"
            case .recentEntry: "最近录入"
            case .cost: "成本从高到低"
            case .artist: "按艺人"
            }
        }

        public static func options(acquisition: Bool) -> [Self] {
            acquisition ? [.recentPurchase, .recentEntry, .oldestPurchase, .cost, .artist] : [.recentEntry, .artist]
        }
    }

    private let records: [Record]
    private let acquisition: Bool

    /// 从账本取已移除副本，保留服务器行序。
    public init(snapshot: LedgerSnapshot) {
        records = snapshot.records.map(Record.init).filter { $0.status == .trash }
        acquisition = snapshot.modules.flatMap { Modules($0).acquisition } ?? true
    }

    /// 设置页回收站张数。
    public var count: Int { records.count }

    /// 用副本 ID 打开只读详情。
    public func record(id: String) -> Record? { records.first { $0.id == id } }

    /// 检索标题、艺人、运输编号、位置、渠道和副本备注。
    public func results(query: String = "", sort: Sort = .recentPurchase) -> [Record] {
        let sort = !acquisition && sort != .artist ? .recentEntry : sort
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let all = sort == .recentEntry || (sort == .recentPurchase || sort == .oldestPurchase) && query.isEmpty
            ? Array(records.reversed()) : records
        if !query.isEmpty {
            let hits = all.map { (record: $0, score: TrashSearch.score($0, query: query)) }.filter { $0.score > 0 }
            return (sort == .recentEntry ? hits : hits.sorted { $0.score > $1.score }).map(\.record)
        }
        switch sort {
        case .recentEntry: return all
        case .recentPurchase: return all.sorted { ($0.date ?? "").prefix(10) > ($1.date ?? "").prefix(10) }
        case .oldestPurchase:
            func date(_ record: Record) -> String { record.date.flatMap { $0.isEmpty ? nil : String($0.prefix(10)) } ?? "9999" }
            return all.sorted { date($0) < date($1) }
        case .cost: return all.sorted { ($0.cost?.decimal ?? -1) > ($1.cost?.decimal ?? -1) }
        case .artist: return all.sorted { ($0.artist ?? "").localizedCompare($1.artist ?? "") == .orderedAscending }
        }
    }
}
