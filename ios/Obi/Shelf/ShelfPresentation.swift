// 库存工具条与汇总的展示文案，对照 web/src/pages/{ShelfPage,ShelfSummary,ShelfListedSeg,ShelfResults}.tsx。
import Foundation
import ObiCore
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
        overseas: Bool, circulation: Bool, medium: ShelfMedium, searching: Bool
    ) -> ShelfEmptyPresentation {
        if searching { return .init(title: "没有找到匹配的专辑", resetTitle: "清除搜索") }
        if medium != .all { return .init(title: "这里没有\(medium.label)", resetTitle: "看全部介质") }
        let title = !circulation ? "从第一张专辑开始" : overseas ? "海外库存是空的" : "库存是空的"
        return .init(title: title, resetTitle: "＋ 添加专辑")
    }
}

// 库存列表、横向卡片共用的买入实付，对照 Cards.tsx、Cover.tsx。
struct ShelfPayment: Equatable {
    let paid: String
    let converted: String?

    init(_ record: Record) {
        guard let price = record.price else { paid = "—"; converted = nil; return }
        let amount = price.decimal + (record.buyPostage?.decimal ?? 0) - (record.coupon?.decimal ?? 0)
        let currency = record.currency ?? .cny
        let formatted = formatAmount(amount, currency: currency)
        paid = currency == .jpy ? formatted : String(formatted.dropFirst()) + " 元"
        if currency == .jpy, let rate = Money(json: record.json["rate"])?.decimal, rate > 0 {
            let style = Decimal.FormatStyle(locale: Locale(identifier: "zh_CN"))
                .precision(.fractionLength(0...1)).rounded(rule: .toNearestOrAwayFromZero)
            converted = "≈ ¥" + (amount * rate / 100).formatted(style)
        } else {
            converted = nil
        }
    }
}
