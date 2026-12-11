// 批量标记上架的平台候选，对照 web/src/forms/ListingForm.tsx。
import Foundation
import ObiCore

public enum ListingChannels {
    public static func suggestions(in snapshot: LedgerSnapshot) -> [String] {
        let channels = snapshot.records.map { $0["listingChannel"]?.stringValue }
            + snapshot.sales.map { $0["channel"]?.stringValue }
        var frequency = ["闲鱼": 0]
        for channel in channels {
            guard let name = channel?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { continue }
            frequency[name, default: 0] += 1
        }
        return Array(frequency.keys.sorted { first, second in
            let a = frequency[first, default: 0], b = frequency[second, default: 0]
            if a != b { return a > b }
            return first.compare(second, locale: Locale(identifier: "zh")) == .orderedAscending
        }.prefix(6))
    }
}
