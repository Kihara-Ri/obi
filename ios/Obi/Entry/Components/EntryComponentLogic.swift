// 录入组件的纯值逻辑，保留条码前导零并计算照片名额与位置。
import Foundation

/// 每个码单独计时，避免跟踪中断或切换码后立即重复提交。
struct BarcodeScanGate {
    private var delivered: [String: Duration] = [:]

    /// 接收单调时间，原样返回首次出现或已过 1.5 秒的 ASCII 数字串。
    mutating func accept(_ payload: String?, at time: Duration) -> String? {
        guard let payload, !payload.isEmpty,
              payload.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        delivered = delivered.filter { time - $0.value < .milliseconds(1500) }
        guard delivered[payload] == nil else { return nil }
        delivered[payload] = time
        return payload
    }
}

/// 照片条的名额与排序位置，使用调用方当前的缩略图顺序。
enum PhotoStripLayout {
    /// 每张照片菜单中的排序操作，按呈现顺序排列。
    enum Move: CaseIterable {
        case first, earlier, later

        /// 菜单与 VoiceOver 使用同一名称。
        var title: String {
            switch self {
            case .first: "设为第一张"
            case .earlier: "前移"
            case .later: "后移"
            }
        }
    }

    /// 处理中、完成和失败的缩略图都占用名额。
    static func remaining(limit: Int, occupied: Int) -> Int {
        max(0, max(0, limit) - max(0, occupied))
    }

    /// 计算动作的最终索引。照片不存在、动作越界或位置不变时返回 nil。
    static func move(_ action: Move, photo id: UUID, in ids: [UUID]) -> (from: Int, to: Int)? {
        guard let from = ids.firstIndex(of: id) else { return nil }
        let to = switch action {
        case .first: 0
        case .earlier: from - 1
        case .later: from + 1
        }
        guard from != to, ids.indices.contains(to) else { return nil }
        return (from, to)
    }
}
