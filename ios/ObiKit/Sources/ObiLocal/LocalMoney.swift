// 金额、日期与分摊。对照 domain_common.py 与 domain_accounting.py，成本缺失始终为 nil，不当 0。
import Foundation
import ObiCore

private let posix = Locale(identifier: "en_US_POSIX")

enum LocalMoney {
    static func parse(_ text: String) -> Decimal? {
        let text = text.stripped
        guard text.matches(#"[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+-]?[0-9]+)?"#) else { return nil }
        return Decimal(string: text, locale: posix)
    }

    /// 选填金额：没填返回 nil，填了就必须在 0 到 10 亿之间。
    static func optional(_ value: JSONValue?, _ name: String) throws -> Decimal? {
        if value.blank { return nil }
        guard let amount = parse(value.pythonText) else { throw LocalRuleError.invalid("\(name)必须是数字") }
        try ensure(amount >= 0 && amount <= 1_000_000_000, "\(name)必须在 0 到 10 亿之间")
        return amount
    }

    static func required(_ value: JSONValue?, _ name: String) throws -> Decimal {
        guard let amount = try optional(value, name) else { throw LocalRuleError.invalid("请填写\(name)") }
        return amount
    }

    /// 账本里已入账的金额，缺失按 0。
    static func stored(_ value: JSONValue?) -> Decimal { value.truthy ? parse(value.pythonText) ?? 0 : 0 }

    static func cents(_ value: Decimal) -> Int {
        var input = value * 100, output = Decimal()
        NSDecimalRound(&output, &input, 0, .plain)
        return NSDecimalNumber(decimal: output).intValue
    }

    static func text(cents: Int) -> String {
        let amount = abs(cents)
        return (cents < 0 ? "-" : "") + "\(amount / 100)." + (amount % 100 < 10 ? "0" : "") + "\(amount % 100)"
    }

    /// 四舍五入到分的定点字符串。
    static func text(_ value: Decimal) -> String { text(cents: cents(value)) }
    static func json(_ value: Decimal) -> JSONValue { .string(text(value)) }

    /// 每份先向下取整到分，余下的分给小数部分最大的几份，总额不变。
    static func allocate(_ total: Decimal, _ weights: [Decimal]) throws -> [String] {
        try ensure(!weights.isEmpty, "请选择专辑")
        let sum = weights.reduce(0, +)
        let weights = sum <= 0 ? weights.map { _ in Decimal(1) } : weights
        let whole = sum <= 0 ? Decimal(weights.count) : sum
        let cents = cents(total)
        let raw = weights.map { python28(Decimal(cents) * $0 / whole) }
        var parts = raw.map { NSDecimalNumber(decimal: floor($0)).intValue }
        let order = raw.indices.sorted {
            let left = raw[$0] - Decimal(parts[$0]), right = raw[$1] - Decimal(parts[$1])
            return left == right ? $0 < $1 : left > right
        }
        for index in order.prefix(max(0, cents - parts.reduce(0, +))) { parts[index] += 1 }
        return parts.map(text(cents:))
    }

    static func even(_ total: Decimal, _ count: Int) throws -> [String] {
        try allocate(total, Array(repeating: 1, count: count))
    }

    private static func floor(_ value: Decimal) -> Decimal {
        var input = value, output = Decimal()
        NSDecimalRound(&output, &input, 0, .down)
        return output
    }

    /// Python Decimal 默认保留 28 位有效数字。余数并列时谁多拿一分取决于这个精度，要与服务器一致。
    private static func python28(_ value: Decimal) -> Decimal {
        guard value > 0 else { return value }
        let digits = value.significand.description.prefix { $0 != "." }.count
        var input = value, output = Decimal()
        NSDecimalRound(&output, &input, 28 - (digits + value.exponent), .bankers)
        return output
    }

    /// 人民币成本。买入金额或汇率未知时返回 nil。
    static func cost(_ record: LocalRow, rate: Decimal?) -> Decimal? {
        let base: Decimal
        if !record["actual"].blank { base = stored(record["actual"]) }
        else if record["price"].blank { return nil }
        else {
            let paid = stored(record["price"]) + stored(record["buyPostage"]) - stored(record["coupon"])
            if record["currency"]?.stringValue == "CNY" { base = paid }
            else if let rate { base = paid * rate / 100 }
            else { return nil }
        }
        return Decimal(cents(base + stored(record["fees"]))) / 100
    }

    /// 包裹某张已计入成本的运输分摊。
    static func shipShare(_ item: LocalRow) -> Decimal {
        stored(item["fee"]) + stored(item["packing"]) + stored(item["duty"])
    }
}

enum LocalDay {
    /// 规范的 YYYY-MM-DD，且日历上存在。
    static func isValid(_ text: String) -> Bool { date(text) != nil }

    static func date(_ text: String) -> Date? {
        guard text.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}") else { return nil }
        let parts = text.split(separator: "-").compactMap { Int($0) }
        let wanted = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard let date = utc.date(from: wanted),
              utc.dateComponents([.year, .month, .day], from: date) == wanted else { return nil }
        return date
    }

    static func text(_ date: Date) -> String {
        let parts = utc.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    static func adding(_ days: Int, to text: String) -> String {
        date(text).map { Self.text($0.addingTimeInterval(Double(days) * 86400)) } ?? text
    }

    static func between(_ start: String, _ end: String) -> Int? {
        guard let start = date(start), let end = date(end) else { return nil }
        return Int((end.timeIntervalSince(start) / 86400).rounded())
    }

    static func clean(_ value: JSONValue?, _ name: String, optional: Bool = false) throws -> String {
        if !value.truthy, optional { return "" }
        let text = value.pythonText
        try ensure(isValid(text), "\(name)格式应为 YYYY-MM-DD")
        return text
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
}
