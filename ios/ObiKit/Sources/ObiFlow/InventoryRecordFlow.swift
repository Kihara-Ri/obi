// 单张副本可用的流转动作，从 InventorySelection.swift 拆出。
import ObiCore

/// 副本详情「流转」区的可用动作，对照 web/src/forms/detail/FlowSection.tsx。
public struct InventoryRecordFlow: Equatable, Sendable {
    /// 手动切换可抵达的库存区。
    public let moveDestination: InventoryShelf?
    /// 库存副本允许移入回收站。
    public let canMoveToTrash: Bool

    /// 结合副本状态与流转模块判定动作。
    public init(record: Record, circulation: Bool) {
        switch record.status {
        case .overseas:
            moveDestination = circulation ? .domestic : nil
            canMoveToTrash = true
        case .domestic:
            moveDestination = circulation ? .overseas : nil
            canMoveToTrash = true
        default:
            moveDestination = nil
            canMoveToTrash = false
        }
    }
}
