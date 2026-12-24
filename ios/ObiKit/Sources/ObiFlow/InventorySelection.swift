// 库存多选与批量条规则，对照 web/src/pages/{ShelfPage,BulkBar}.tsx 与 web/src/core/reservations.ts。
import ObiCore

/// 库存多选，保留网页 Set 的勾选顺序与当前结果的可见范围。
public struct InventorySelection: Equatable, Sendable {
    /// 所选副本 ID。切换筛选时只改变可见选择。
    public private(set) var ids: [String] = []
    /// 移动端是否显式开启选择模式。
    public private(set) var isSelecting = false

    /// 创建空选择。
    public init() {}

    /// 开启选择模式，可在还未勾选时显示批量条。
    public mutating func begin() { isSelecting = true }

    /// 当前筛选结果中可以选择的副本，按筛选后的顺序返回。
    public static func selectableIDs(in results: [Record]) -> [String] {
        results.compactMap { record in
            guard record.status == .overseas || record.status == .domestic else { return nil }
            return record.id
        }
    }

    /// 当前结果里的所选 ID，按勾选顺序返回。
    public func visibleIDs(in results: [Record]) -> [String] {
        let visible = Set(Self.selectableIDs(in: results))
        return ids.filter(visible.contains)
    }

    /// 向批量条报告全选状态。
    public func allSelected(in results: [Record]) -> Bool {
        let all = Set(Self.selectableIDs(in: results))
        return !all.isEmpty && all.isSubset(of: ids)
    }

    /// 单张切换。在途、已交易和回收站副本没有选择入口。
    public mutating func toggle(_ record: Record) {
        guard let id = Self.selectableIDs(in: [record]).first else { return }
        if let index = ids.firstIndex(of: id) { ids.remove(at: index) }
        else { ids.append(id) }
    }

    /// 只增删当前结果，保留筛选外的勾选和原顺序。
    public mutating func toggleAll(in results: [Record]) {
        let all = Self.selectableIDs(in: results)
        var selected = Set(ids)
        let visible = Set(all)
        if visible.isSubset(of: selected) {
            ids.removeAll(where: visible.contains)
        } else {
            ids += all.filter { selected.insert($0).inserted }
        }
    }

    /// 清空所选并退出选择模式。
    public mutating func exit() {
        ids = []
        isSelecting = false
    }
}

/// 当前库存页面。
public enum InventoryShelf: Sendable {
    /// 国内库存，关闭周转时对应统一收藏页。
    case domestic
    /// 海外库存。
    case overseas
}

/// 批量条的操作及其实际生效副本。
public struct InventoryBulkAction: Equatable, Sendable {
    /// 可供界面绑定到相应表单或请求的操作。
    public enum Kind: Hashable, Sendable {
        /// 打包运输。
        case ship
        /// 加入已有包裹。
        case joinShipment
        /// 合单售出。
        case sell
        /// 标记上架。
        case list
        /// 取消上架。
        case unlist
        /// 调回海外。
        case toOverseas
        /// 移入回收站。
        case moveToTrash
    }

    /// 操作类型。
    public let kind: Kind
    /// 与网页一致的操作名称。
    public let label: String
    /// 本操作生效的 ID，保留勾选顺序。
    public let ids: [String]
    /// 无法执行时的原因。
    public var disabledReason: String? { ids.isEmpty ? "请先选择专辑" : nil }
    /// 是否采用主操作样式。
    public var primary: Bool { kind == .ship || kind == .sell }

    /// 生成库存批量条。results 是筛选前的库存范围，快照提供模块、预定与包裹。
    public static func available(
        selection: InventorySelection, results: [Record], shelf: InventoryShelf, snapshot: LedgerSnapshot
    ) -> [Self] {
        available(selection: selection, results: results, shelf: shelf, context: InventoryContext(snapshot))
    }

    public static func available(
        selection: InventorySelection, results: [Record], shelf: InventoryShelf, context: InventoryContext
    ) -> [Self] {
        let modules = context.modules.map(Modules.init)
        let circulation = modules?.circulation ?? true
        let trading = modules?.trading ?? true
        let scoped = results.filter { record in
            if shelf == .overseas { return circulation && record.status == .overseas }
            return record.status == .domestic || !circulation && record.status == .overseas
        }
        let selected = selection.visibleIDs(in: scoped)
        var actions: [Self] = []
        if shelf == .overseas {
            guard circulation else { return [] }
            actions.append(.init(kind: .ship, label: "打包运输", ids: selected))
            if context.shipments.contains(where: { $0["status"]?.stringValue == "transit" }) {
                actions.append(.init(kind: .joinShipment, label: "加入已有包裹", ids: selected))
            }
        } else if trading {
            actions.append(.init(kind: .sell, label: "合单售出", ids: selected))
        }
        if trading {
            let listed = Set(scoped.filter { $0.listed == true }.compactMap(\.id))
            let held = reservedIDs(in: context.settings)
            let on = selected.filter(listed.contains)
            let off = selected.filter { !listed.contains($0) && !held.contains($0) }
            let mixed = !on.isEmpty && !off.isEmpty
            if !off.isEmpty || selected.isEmpty {
                actions.append(.init(kind: .list, label: mixed ? "上架 \(off.count) 张" : "标记上架", ids: off))
            }
            if !on.isEmpty {
                actions.append(.init(kind: .unlist, label: mixed ? "下架 \(on.count) 张" : "取消上架", ids: on))
            }
        }
        if shelf == .domestic && circulation {
            actions.append(.init(kind: .toOverseas, label: "调回海外", ids: selected))
        }
        actions.append(.init(kind: .moveToTrash, label: "移入回收站", ids: selected))
        return actions
    }

    private static func reservedIDs(in settings: JSONValue) -> Set<String> {
        guard let doc = settings["reservations-v1"], doc["revision"]?.intValue != nil,
              let people = doc["people"]?.arrayValues else { return [] }
        let orders = people.flatMap { $0["orders"]?.arrayValues ?? [] }
        let items = orders.flatMap { $0["items"]?.arrayValues ?? [] }
        return Set(items.compactMap { $0["status"]?.stringValue == "found" ? $0["recordId"]?.stringValue : nil })
    }
}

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
