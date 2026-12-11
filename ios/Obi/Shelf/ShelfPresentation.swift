// 库存工具条与汇总的展示文案，对照 web/src/pages/{ShelfPage,ShelfSummary,ShelfListedSeg,ShelfResults}.tsx。
import ObiShelf

enum ShelfDisplay: String, Sendable {
    case list, cards

    var other: Self { self == .list ? .cards : .list }
    var label: String { self == .list ? "列表视图" : "卡片视图" }
    var icon: String { self == .list ? "list.bullet" : "square.grid.2x2" }
}

struct ShelfEmptyPresentation: Equatable {
    let title: String
    let resetTitle: String?
}

enum ShelfPresentation {
    static func location(_ label: String, count: Int) -> String { "\(label) \(count)" }
    static func count(_ count: Int) -> String { "\(count) 张" }
    static func costMissing(_ count: Int) -> String { "另有 \(count) 张成本待补，未计入" }
    static func reviewCount(_ count: Int) -> String { "\(count) 张未核对版本" }
    static func reviewAction(active: Bool) -> String { active ? "显示全部" : "只看这些" }

    static func costTitle(circulation: Bool, count: Int) -> String {
        circulation ? "总成本" : "总成本 · \(self.count(count))"
    }

    static func hasActiveFilters(medium: ShelfMedium, filter: ShelfFilter) -> Bool {
        medium != .all || filter == .review
    }

    static func listingSelection(_ filter: ShelfFilter) -> ShelfFilter {
        filter == .review ? .all : filter
    }

    static func listingCount(_ filter: ShelfFilter, results: ShelfResults) -> Int? {
        switch filter {
        case .listed: results.listedCount
        case .unlisted: results.unlistedCount
        default: nil
        }
    }

    static func listingLabel(_ filter: ShelfFilter, results: ShelfResults, spoken: Bool = false) -> String {
        guard let count = listingCount(filter, results: results) else { return filter.label }
        let label = "\(filter.label) \(count)"
        guard spoken else { return label }
        return label + (canChoose(filter, results: results) ? " 张" : " 张，不可选")
    }

    static func canChoose(_ filter: ShelfFilter, results: ShelfResults) -> Bool {
        filter == results.filter || listingCount(filter, results: results) != 0
    }

    static func searchPrompt(acquisition: Bool) -> String {
        acquisition ? "搜索专辑、艺人或渠道…" : "搜索专辑或艺人…"
    }

    static func inventoryEmpty(
        scopeIsEmpty: Bool, overseas: Bool, circulation: Bool, medium: ShelfMedium,
        searching: Bool, results: ShelfResults
    ) -> ShelfEmptyPresentation {
        if scopeIsEmpty {
            let title = !circulation ? "从第一张专辑开始" : overseas ? "海外库存是空的" : "库存是空的"
            return ShelfEmptyPresentation(title: title, resetTitle: nil)
        }
        let title: String
        if searching && results.listedCount + results.unlistedCount == 0 {
            title = "没有找到匹配的专辑"
        } else {
            switch results.filter {
            case .listed: title = "没有已上架的专辑"
            case .unlisted: title = "没有未上架的专辑"
            case .review: title = "没有未核对版本"
            case .all: title = medium == .all ? "没有找到匹配的专辑" : "这里没有\(medium.label)"
            }
        }
        return ShelfEmptyPresentation(title: title, resetTitle: "显示全部")
    }
}
