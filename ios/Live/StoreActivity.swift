// 逛店查重在灵动岛和锁屏上的内容。只含张数、专辑名和有没有买过，不含价格与客户。
import ActivityKit
import AppIntents

struct StoreAttributes: ActivityAttributes {
    enum Finding: String, Codable, Hashable { case owned, history, missing }

    struct ContentState: Codable, Hashable {
        /// 这次逛店查过的不同条码数。
        var count: Int
        /// 专辑名，查不到时是条码。开了应用锁时为空。
        var title: String?
        var artist: String?
        var finding: Finding
        var copies: Int
    }
}

/// 灵动岛和锁屏上的「结束」。应用已被系统关闭时也能收掉。
struct EndStoreCheck: LiveActivityIntent {
    static let title: LocalizedStringResource = "结束逛店查重"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        for activity in Activity<StoreAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        return .result()
    }
}
