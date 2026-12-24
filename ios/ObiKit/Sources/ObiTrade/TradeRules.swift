// 校验交易金额、日期和渠道，对照 web/src/forms/{SaleForm,SalePrices,form-feedback}.tsx 与 domain.py。
import Foundation
import ObiCore

/// 可定位到表单控件的校验问题。
public struct TradeIssue: LocalizedError, Equatable, Sendable {
    /// 对应的表单控件。
    public enum Field: Equatable, Sendable {
        /// 所选的副本。
        case selection
        /// 某张副本的成交价。
        case price(String)
        /// 整单费用字段。
        case fee(SaleFees.Field)
        /// 售出、到账或退款日期。
        case date
        /// 买家地址或称呼。
        case address
        /// 已收定金。
        case deposit
        /// 退款场景。
        case refundMode
        /// 退款总额。
        case refund
        /// 寄回运费。
        case returnPostage
        /// 销售单或动作状态。
        case sale
    }

    /// 需要定位的字段。
    public let field: Field
    /// 与网页校验或服务端相同的提示。
    public let message: String
    /// 本地化错误文案。
    public var errorDescription: String? { message }

    init(_ field: Field, _ message: String) {
        self.field = field
        self.message = message
    }
}

/// 交易表单共用的输入规则。
public enum TradeRules {
    /// 私下交易的渠道值。
    public static let privateChannel = "私人"

    /// 网页的「今天」使用设备时区的公历日期。
    public static func today(now: Date = .now, timeZone: TimeZone = .current) -> String {
        formatter(timeZone: timeZone).string(from: now)
    }

    /// 判断是否为私人渠道，兼容旧值的首尾空白。
    public static func isPrivate(_ channel: String?) -> Bool {
        channel?.trimmingCharacters(in: .whitespacesAndNewlines) == privateChannel
    }

    /// 按销售单渠道频次取前六，保留上次及当前渠道，「私人」置尾。
    public static func channels(in snapshot: LedgerSnapshot, saved: String, current: String) -> [String] {
        let names = snapshot.sales.compactMap { Sale($0).channel }.filter { !$0.isEmpty }
        let frequency = Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
        let locale = Locale(identifier: "zh_CN")
        let history = frequency.keys.sorted { a, b in
            if frequency[a] != frequency[b] { return frequency[a, default: 0] > frequency[b, default: 0] }
            let comparison = a.compare(b, locale: locale)
            return comparison == .orderedSame ? a < b : comparison == .orderedAscending
        }.prefix(6).filter { !isPrivate($0) }
        var extras: [String] = []
        for name in [saved, current] where !name.isEmpty && !isPrivate(name)
            && !history.contains(name) && !extras.contains(name) {
            extras.append(name)
        }
        return extras + history + [privateChannel]
    }

    /// 复用网页金额框的清空、前导零与整数输入规则。
    public static func editedAmount(_ text: String, integer: Bool = false, zeroOnEmpty: Bool = true) -> String {
        var raw = text
        if integer {
            raw = String(text.prefix(while: { $0 != "." }).filter { "0123456789".contains($0) })
        }
        if raw.isEmpty && zeroOnEmpty { return "0" }
        return raw.replacingOccurrences(of: #"^0+(?=[0-9])"#, with: "", options: .regularExpression)
    }

    // 交易列表每行都要算天数，格式器建立很慢，只建一次。
    private static let utcDay = formatter(timeZone: TimeZone(secondsFromGMT: 0)!)

    static func dateValue(_ value: String) -> Date? {
        let format = utcDay
        guard value.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}/) != nil,
              let date = format.date(from: value), format.string(from: date) == value else { return nil }
        return date
    }

    private static func formatter(timeZone: TimeZone) -> DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = Calendar(identifier: .gregorian)
        format.timeZone = timeZone
        format.dateFormat = "yyyy-MM-dd"
        return format
    }

    static func decimal(_ text: String) -> Decimal? {
        if let money = Money(text) { return money.decimal }
        // HTML 数字输入也允许 .5 和指数。线上逐字保留，预览才解析。
        guard let number = text.wholeMatch(of: /(-?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+))(?:[eE]([+-]?[0-9]+))?/) else {
            return nil
        }
        var mantissa = String(number.output.1)
        if mantissa.hasPrefix(".") { mantissa = "0" + mantissa }
        if mantissa.hasPrefix("-.") { mantissa = "-0" + mantissa.dropFirst() }
        guard let money = Money(mantissa) else { return nil }
        guard let exponent = number.output.2 else { return money.decimal }
        guard let power = Int16(exponent) else { return nil }
        var source = money.decimal
        var result = Decimal()
        return NSDecimalMultiplyByPowerOf10(&result, &source, power, .plain) == .noError ? result : nil
    }

    static func rounded(_ decimal: Decimal, scale: Int) -> Decimal {
        var value = decimal
        var result = Decimal()
        NSDecimalRound(&result, &value, scale, .plain)
        return result
    }

    static func integerText(_ text: String) -> String {
        guard let value = decimal(text) else { return text }
        // Math.round 的平局向正无穷；保留负输入供提交校验。
        let rounded = value < 0 ? -roundedUpHalf(-value) : rounded(value, scale: 0)
        return NSDecimalNumber(decimal: rounded).stringValue
    }

    private static func roundedUpHalf(_ positive: Decimal) -> Decimal {
        var shifted = positive - Decimal(string: "0.5")!
        var result = Decimal()
        NSDecimalRound(&result, &shifted, 0, .up)
        return result
    }

    static func amountIssue(_ text: String, field: TradeIssue.Field, label: String,
                            currency: Currency = .cny, optional: Bool = false, maximum: Money? = nil) -> TradeIssue? {
        if text.isEmpty { return optional ? nil : TradeIssue(field, "请填写此项") }
        guard let value = decimal(text) else { return TradeIssue(field, "请检查此项的输入") }
        if value < 0 { return TradeIssue(field, "请输入不小于 0 的数值") }
        if let maximum, value > maximum.decimal {
            return TradeIssue(field, "请输入不大于 \(maximum.original) 的数值")
        }
        if currency == .cny && value != rounded(value, scale: 2) {
            return TradeIssue(field, "请输入符合精度要求的数值")
        }
        if value > 1_000_000_000 { return TradeIssue(field, "\(label)必须在 0 到 10 亿之间") }
        return nil
    }

    /// 徽标和日期块里的短日期，如「2月10日」。
    public static func monthDay(_ day: String) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 ? "\(parts[1])月\(parts[2])日" : day
    }

    static func dateIssue(_ value: String, _ label: String) -> TradeIssue? {
        dateValue(value) == nil ? TradeIssue(.date, "\(label)格式应为 YYYY-MM-DD") : nil
    }
}
