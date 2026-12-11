// 提供与网页状态语义一致的副本分组及数量，保持副本原始相对顺序。

/// 浏览分类，与实物副本状态一一对应。
public enum ShelfGroup: CaseIterable, Sendable {
    /// 国内库存。
    case domestic
    /// 海外库存。
    case overseas
    /// 海外在途副本。
    case transit
    /// 已记录售出且等待买家确认收货的副本。
    case shipping
    /// 已售出的副本。
    case sold
    /// 回收站。
    case trash
}

/// 按状态取得副本和数量的纯值选择器。
public struct RecordGroups: Equatable, Sendable {
    private let groups: [ShelfGroup: [Record]]
    private let mergedCollection: [Record]

    /// 对副本行分组，保留输入相对顺序。缺失或未知状态保留在原始行中。
    public init(records: [JSONValue]) {
        var groups: [ShelfGroup: [Record]] = [:]
        var mergedCollection: [Record] = []
        for row in records {
            let record = Record(row)
            let group: ShelfGroup
            switch record.status {
            case .domestic: group = .domestic
            case .overseas: group = .overseas
            case .transit: group = .transit
            case .shipping: group = .shipping
            case .sold: group = .sold
            case .trash: group = .trash
            case .other, nil: continue
            }
            groups[group, default: []].append(record)
            if group == .domestic || group == .overseas || group == .transit {
                mergedCollection.append(record)
            }
        }
        self.groups = groups
        self.mergedCollection = mergedCollection
    }

    /// 指定分组的副本列表。
    public subscript(group: ShelfGroup) -> [Record] { groups[group, default: []] }

    /// 指定分组的实物副本数量。
    public func count(in group: ShelfGroup) -> Int { self[group].count }

    /// 网页库存入口的副本数。关闭跨境流通时合计国内、海外和在途。
    public func inventoryCount(circulationEnabled: Bool) -> Int {
        circulationEnabled ? count(in: .domestic) + count(in: .overseas) : mergedCollection.count
    }

    /// 网页国内库存入口的列表。关闭跨境流通时成为合并的「我的收藏」。
    public func domesticShelf(circulationEnabled: Bool) -> [Record] {
        circulationEnabled ? self[.domestic] : mergedCollection
    }
}
