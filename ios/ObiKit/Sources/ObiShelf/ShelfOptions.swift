// 库存与回收站的筛选、排序及选项文案，对照 web/src/pages/{ShelfPage,ShelfListedSeg,ShelfSummary}.tsx。
import ObiCore

public enum ShelfMedium: String, CaseIterable, Sendable {
    case all, cd, vinyl

    public var label: String {
        switch self {
        case .all: "全部介质"
        case .cd: "CD"
        case .vinyl: "黑胶"
        }
    }

    func includes(_ record: Record) -> Bool {
        self == .all || PhysicalMedium.recorded(record.releaseInfo?.json).rawValue == rawValue
    }

    public static func hasVinyl(in records: [JSONValue]) -> Bool {
        records.contains { PhysicalMedium.recorded($0["releaseInfo"]) == .vinyl }
    }
}

public enum ShelfFilter: String, CaseIterable, Sendable {
    case all, listed, unlisted, review

    public var label: String {
        switch self {
        case .all: "全部"
        case .listed: "已上架"
        case .unlisted: "未上架"
        case .review: "未核对版本"
        }
    }

    public static let listingOptions: [Self] = [.all, .listed, .unlisted]

    public func effective(trading: Bool) -> Self {
        trading || self == .review ? self : .all
    }

    func includes(_ record: Record) -> Bool {
        switch self {
        case .all: true
        case .listed: record.listed == true
        case .unlisted: record.listed != true
        case .review: Self.needsReview(record)
        }
    }

    static func needsReview(_ record: Record) -> Bool {
        guard record.status != .trash, record.status != .sold else { return false }
        let info = record.releaseInfo
        return info?.pendingRelease == "1" || (info?.manualRelease != "1"
            && (CatalogSource.bound(to: info?.json) == nil || CatalogSource.isDigitalReference(info?.json)))
    }
}

public enum ShelfSort: String, Sendable {
    case recentPurchase, recentEntry, oldestPurchase, cost, artist, recentListing, oldestListing

    public var label: String {
        switch self {
        case .recentPurchase: "最近买入"
        case .recentEntry: "最近录入"
        case .oldestPurchase: "最早买入"
        case .cost: "成本从高到低"
        case .artist: "按艺人"
        case .recentListing: "最近上架"
        case .oldestListing: "最早上架"
        }
    }

    public var byListing: Bool { self == .recentListing || self == .oldestListing }
    var byPurchase: Bool { self == .recentPurchase || self == .oldestPurchase }

    public static func options(acquisition: Bool, listed: Bool) -> [Self] {
        let base: [Self] = acquisition
            ? [.recentPurchase, .recentEntry, .oldestPurchase, .cost, .artist] : [.recentEntry, .artist]
        return listed ? [.recentListing, .oldestListing] + base : base
    }

    public func effective(acquisition: Bool, listed: Bool) -> Self {
        Self.options(acquisition: acquisition, listed: listed).contains(self) ? self : .recentEntry
    }
}

public struct ShelfSortPreferences: Equatable, Sendable {
    public var base: ShelfSort = .recentPurchase
    private var listed: ShelfSort = .recentListing

    public init() {}

    public subscript(listedScope: Bool) -> ShelfSort {
        // App.tsx DEFAULT_SHELF_SORT：已上架独立以最近上架起步。
        get { listedScope ? listed : base }
        set {
            if listedScope { listed = newValue } else { base = newValue }
        }
    }
}
