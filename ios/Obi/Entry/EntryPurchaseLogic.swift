// 购买行的金额输入、报价预览与本地历史渠道建议。
import Foundation
import ObiCore

enum EntryAmount {
    static func modelText(_ raw: String, integer: Bool) -> String? {
        let text = raw.precomposedStringWithCompatibilityMapping
        var hasPoint = false
        for char in text {
            if char.isASCII && char.isNumber { continue }
            guard char == ".", !integer, !hasPoint else { return nil }
            hasPoint = true
        }
        if text == "." { return "" }
        return text.hasPrefix(".") ? "0" + text : text
    }

    static func forParsing(_ text: String) -> String {
        text.hasSuffix(".") ? String(text.dropLast()) : text
    }

    static func paid(price: String, postage: String, coupon: String) -> Decimal? {
        guard let amount = value(price) else { return nil }
        return amount + (value(postage) ?? 0) - (value(coupon) ?? 0)
    }

    static func paidHint(price: String, postage: String, coupon: String, currency: Currency) -> String? {
        guard (value(postage) ?? 0) != 0 || (value(coupon) ?? 0) != 0
        else { return nil }
        guard let paid = paid(price: price, postage: postage, coupon: coupon) else { return "实付待补（先填买入金额）" }
        if paid < 0 { return "优惠超过了买入金额加运费" }
        return "实付 " + formatAmount(paid, currency: currency)
    }

    static func value(_ text: String) -> Decimal? { Money(forParsing(text))?.decimal }
}

enum EntryShopSuggestions {
    /// 同名不同空白／大小写先归并，显示使用最多的写法；同频按已用顺序择写法。
    static func sorted(_ locations: [String], matching query: String = "") -> [String] {
        var names: [String: [String: Int]] = [:]
        var firstSeen: [String: Int] = [:]
        for (index, raw) in locations.enumerated() {
            guard let name = raw.whenFilled else { continue }
            names[key(name), default: [:]][name, default: 0] += 1
            if firstSeen[name] == nil { firstSeen[name] = index }
        }
        let match = key(query)
        let groups = names.compactMap { normalized, spellings -> (name: String, count: Int)? in
            guard match.isEmpty || normalized.contains(match) else { return nil }
            let spelling = spellings.sorted {
                $0.value == $1.value ? firstSeen[$0.key, default: 0] < firstSeen[$1.key, default: 0] : $0.value > $1.value
            }.first
            return spelling.map { ($0.key, spellings.values.reduce(0, +)) }
        }
        return groups.sorted { a, b in
            if a.count != b.count { return a.count > b.count }
            let order = a.name.compare(b.name, locale: Locale(identifier: "zh"))
            return order == .orderedSame ? a.name < b.name : order == .orderedAscending
        }.map(\.name)
    }

    private static func key(_ name: String) -> String {
        name.lowercased().filter { !$0.isWhitespace }
    }
}

enum EntryPurchaseDay {
    static let style = Date.VerbatimFormatStyle(format: "\(year: .padded(4))-\(month: .twoDigits)-\(day: .twoDigits)",
                                                locale: Locale(identifier: "en_US_POSIX"),
                                                timeZone: .current, calendar: Calendar(identifier: .gregorian))

    static func parse(_ day: String) -> Date? { try? style.parseStrategy.parse(day) }
}

struct EntryRate: Equatable {
    let quoteDate: String?
    let rate: Decimal?
    let status: String
    let provisional: Bool

    init(_ raw: JSONValue) {
        quoteDate = raw["quoteDate"]?.stringValue
        if case .number(let text) = raw["rate"] { rate = Money(text)?.decimal }
        else { rate = Money(json: raw["rate"])?.decimal }
        status = raw["status"]?.stringValue ?? ""
        provisional = raw["provisional"]?.boolValue == true
    }

    func hint(requested: String) -> String {
        if status == "future" { return "未来汇率未知" }
        guard let rate else { return "暂无可靠汇率" }
        let prefix = quoteDate.flatMap { $0 != requested || provisional ? $0 + " 报价 · " : nil } ?? ""
        return prefix + "100 円 = " + formatAmount(rate, currency: .cny)
    }
}
