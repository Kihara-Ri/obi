// 把店内连续查重接到灵动岛：第一次查到结果时出现，关闭扫码页或点「结束」时收起。
import ActivityKit
import Foundation

@MainActor final class StoreVisit {
    private var activity: Activity<StoreAttributes>?
    private var tally = StoreTally()

    func record(_ check: StoreCheck, hidden: Bool = DeviceGate.shared.enabled) {
        // 应用被系统关闭后重新打开，接着原来的张数，不另起一个。
        let current = activity ?? Activity<StoreAttributes>.activities.first
        if let current, current.activityState == .active || current.activityState == .stale {
            if activity == nil { tally = StoreTally(before: current.content.state.count) }
            activity = current
        } else {
            activity = nil
            tally = StoreTally()
        }
        tally.add(check.code)
        let content = ActivityContent(state: tally.state(check, hidden: hidden), staleDate: nil)
        if let activity {
            Task { [id = activity.id] in await Self.update(id, content) }
        } else {
            // 用户关掉实时活动时照常查重，只是不显示。
            activity = try? Activity.request(attributes: StoreAttributes(), content: content)
        }
    }

    private nonisolated static func update(_ id: String, _ content: ActivityContent<StoreAttributes.ContentState>) async {
        await Activity<StoreAttributes>.activities.first { $0.id == id }?.update(content)
    }

    func end() {
        activity = nil
        Task { _ = try? await EndStoreCheck().perform() }
    }
}

struct StoreTally {
    private var keys: Set<String> = []
    private let before: Int

    init(before: Int = 0) { self.before = before }

    mutating func add(_ code: String) {
        if let key = StoreCheck.key(code) { keys.insert(key) }
    }

    /// 开了应用锁时，锁屏上不出现专辑名。
    func state(_ check: StoreCheck, hidden: Bool) -> StoreAttributes.ContentState {
        let finding: StoreAttributes.Finding = switch check.finding {
        case .owned: .owned
        case .history: .history
        case .missing: .missing
        }
        let record = check.copies.first?.record
        return .init(count: before + keys.count,
                     title: hidden ? nil : record?.title?.whenFilled ?? check.code,
                     artist: hidden ? nil : record?.artist?.whenFilled,
                     finding: finding,
                     copies: finding == .owned ? check.copies.filter { $0.record.collected }.count : 0)
    }
}
