// 库存页的分组、筛选和排序结果。输入没变时沿用上一次，勾选、左滑和切页不再重算整本账。
import ObiCore
import ObiFlow
import ObiReserve
import ObiShelf
import ObiSync

struct ShelfPageData {
    struct Input: Equatable {
        // 数组未改动时共用存储，相等比较不必逐行进行。
        let records: [JSONValue]
        let context: InventoryContext
        let overseas: Bool
        let query: String
        let medium: ShelfMedium
        let filter: ShelfFilter
        let sorts: ShelfSortPreferences
    }

    let modules: LedgerModules
    let groups: RecordGroups
    let overseas, listedScope, hasVinyl: Bool
    let medium: ShelfMedium
    let records: [Record]
    let results: ShelfResults
    let visible: [Record]
    let order: [CopyLink]
    let available: ListingAvailability
    let holds: [String: ReserveHold]

    @MainActor init(_ input: Input) {
        modules = LedgerModules(modules: input.context.modules)
        groups = SharedGroups.of(input.records)
        overseas = modules.circulation && input.overseas
        records = overseas ? groups[.overseas] : groups.domesticShelf(circulationEnabled: modules.circulation)
        listedScope = input.filter.effective(trading: modules.trading) == .listed
        hasVinyl = ShelfMedium.hasVinyl(in: input.records)
        medium = hasVinyl ? input.medium : .all
        results = ShelfResults(records, query: input.query, medium: medium, filter: input.filter,
                               sort: input.sorts[listedScope], acquisition: modules.acquisition, trading: modules.trading)
        visible = results.records
        order = visible.compactMap { $0.id.map(CopyLink.init) }
        available = ListingAvailability(records: visible, context: input.context)
        holds = modules.trading ? ReserveLedger(settings: input.context.settings).holds : [:]
    }
}

/// 只留最近一次结果。不参与观察，写入不会触发刷新。
@MainActor final class ShelfPageCache {
    private var input: ShelfPageData.Input?
    private var page: ShelfPageData?
    private var queue: (previews: [PendingRecordPreview], handoffs: [NewRecordHandoff])?
    private var rows: [InventoryEntryItem] = []

    func page(_ next: ShelfPageData.Input) -> ShelfPageData {
        if let page, input == next { return page }
        let fresh = ShelfPageData(next)
        input = next
        page = fresh
        queue = nil
        return fresh
    }

    /// 须在 page(_:) 之后调用，行随当前结果和新增队列变化。
    func rows(previews: [PendingRecordPreview], handoffs: [NewRecordHandoff],
              make: () -> [InventoryEntryItem]) -> [InventoryEntryItem] {
        if let queue, queue.previews == previews, queue.handoffs == handoffs { return rows }
        rows = make()
        queue = (previews, handoffs)
        return rows
    }
}

/// 底栏计数和库存页共用同一份分组。
@MainActor enum SharedGroups {
    private static var latest: (records: [JSONValue], groups: RecordGroups)?

    static func of(_ records: [JSONValue]) -> RecordGroups {
        if let latest, latest.records == records { return latest.groups }
        let groups = RecordGroups(records: records)
        latest = (records, groups)
        return groups
    }
}
