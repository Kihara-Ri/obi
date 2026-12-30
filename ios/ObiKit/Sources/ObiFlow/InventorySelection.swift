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

    /// 同款数量按现有成员顺序增减，保留已选成员及组外选择；交易请求仍逐张传 ID。
    public mutating func setQuantity(_ quantity: Int, in members: [String]) {
        let group = Set(members)
        let n = max(0, min(quantity, group.count))
        let keep = Array(ids.filter(group.contains).prefix(n))
        let kept = Set(keep)
        ids.removeAll { group.contains($0) && !kept.contains($0) }
        var selected = Set(ids)
        for member in members where ids.filter(group.contains).count < n {
            if selected.insert(member).inserted { ids.append(member) }
        }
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
        /// 把已预定的专辑交付给这位客户。
        case deliver(personID: String)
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
    /// 是否采用主操作样式。一条批量栏只有一个。
    public let primary: Bool

    init(kind: Kind, label: String, ids: [String], primary: Bool = false) {
        self.kind = kind
        self.label = label
        self.ids = ids
        self.primary = primary
    }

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
            actions.append(.init(kind: .ship, label: "打包运输", ids: selected, primary: true))
            if context.shipments.contains(where: { $0["status"]?.stringValue == "transit" }) {
                actions.append(.init(kind: .joinShipment, label: "加入已有包裹", ids: selected))
            }
        } else if trading {
            // 已预定的交付给各自的客户，没预定的才合单售出，混选时写明张数。
            let owners = reservedOwners(in: context.settings)
            let owned = selected.compactMap { owners[$0] }
            var customers: [Owner] = []
            for owner in owned where !customers.contains(owner) { customers.append(owner) }
            for customer in customers {
                let ids = selected.filter { owners[$0] == customer }
                let name = customers.count > 1 ? customer.name + " " : ""
                actions.append(.init(kind: .deliver(personID: customer.id), label: "交付 \(name)\(ids.count) 张",
                                     ids: ids, primary: actions.isEmpty))
            }
            let free = selected.filter { owners[$0] == nil }
            if !free.isEmpty || selected.isEmpty {
                actions.append(.init(kind: .sell, label: customers.isEmpty ? "合单售出" : "售出 \(free.count) 张",
                                     ids: free, primary: customers.isEmpty))
            }
        }
        if trading {
            let listed = Set(scoped.filter { $0.listed == true }.compactMap(\.id))
            let held = Set(reservedOwners(in: context.settings).keys)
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
    private struct Owner: Equatable { let id, name: String }
    /// 已找到、尚未交付的副本归哪位客户。
    private static func reservedOwners(in settings: JSONValue) -> [String: Owner] {
        guard let doc = settings["reservations-v1"], doc["revision"]?.intValue != nil,
              let people = doc["people"]?.arrayValues else { return [:] }
        var owners: [String: Owner] = [:]
        for person in people {
            let owner = Owner(id: person["id"]?.stringValue ?? "", name: person["name"]?.stringValue ?? "")
            for item in (person["orders"]?.arrayValues ?? []).flatMap({ $0["items"]?.arrayValues ?? [] })
            where item["status"]?.stringValue == "found" {
                if let id = item["recordId"]?.stringValue { owners[id] = owner }
            }
        }
        return owners
    }
}
