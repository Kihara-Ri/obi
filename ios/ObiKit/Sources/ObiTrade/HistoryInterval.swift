// 按自然日跨组计算。对照 web/src/core/copy-history.ts 的 historyIntervals。
import Foundation
import ObiCore

/// 已完成的间隔和截至今天的等待时长共用一个比例尺。
public struct HistoryInterval: Equatable, Sendable {
    public let days: Int
    public let label: String
    public let transit: Bool
    public private(set) var length: Double = 0

    /// 和 groups、steps 下标一一对应。预告和撤销不打断时间轴。
    public static func timeline(_ groups: [CopyHistoryGroup], today: String) -> [[HistoryInterval?]] {
        var previous: CopyHistoryStep?
        var longest = 0
        var result = groups.map { group in
            group.steps.map { step -> HistoryInterval? in
                guard !step.undone else { return nil }
                if step.next {
                    guard let start = step.waitingSince.flatMap(TradeRules.dateValue),
                          let end = TradeRules.dateValue(today), end >= start else { return nil }
                    let days = Int(end.timeIntervalSince(start) / 86400)
                    longest = max(longest, days)
                    return HistoryInterval(days: days, label: days == 0 ? "今天开始" : "已等 \(days) 天", transit: false)
                }
                defer { previous = step }
                guard let from = previous, let start = TradeRules.dateValue(from.date),
                      let end = TradeRules.dateValue(step.date), end >= start else { return nil }
                let days = Int((end.timeIntervalSince(start) / 86400).rounded())
                longest = max(longest, days)
                let transit = from.kind == .send && step.kind == .arrive && step.source != nil && step.source == from.source
                let prefix = transit ? "路上" : from.title.count <= 7 ? from.title + "后" : "相隔"
                let label = days == 0 ? from.title + "当天" : "\(prefix) \(days) 天"
                return HistoryInterval(days: days, label: label, transit: transit)
            }
        }
        let scale = min(10, 112 / Double(max(1, longest)))
        for g in result.indices {
            for s in result[g].indices {
                if let days = result[g][s]?.days { result[g][s]?.length = Double(days) * scale }
            }
        }
        return result
    }
}

/// 买入至最近一次有效售出，回库后重新按原买入日算到今天。
public struct HoldingDuration: Equatable, Sendable {
    public let purchase: String
    public let sale: String?
    public let days: Int

    public init?(record: Record, history: CopyHistory, today: String) {
        guard let purchase = record.date, let start = TradeRules.dateValue(purchase),
              let now = TradeRules.dateValue(today) else { return nil }
        self.purchase = purchase
        switch record.status {
        case .shipping, .sold:
            guard let sold = history.groups.last?.steps.first(where: { $0.kind == .sold && !$0.undone }) else { return nil }
            sale = sold.date
        case .domestic, .overseas, .transit:
            sale = nil
        default: return nil
        }
        guard let end = TradeRules.dateValue(sale ?? today), start <= end, end <= now else { return nil }
        days = Int(end.timeIntervalSince(start) / 86400)
    }
}
