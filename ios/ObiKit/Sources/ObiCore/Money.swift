// 解析服务器的十进制金额，并以原币种精度格式化显示。
import Foundation

/// 账本支持的币种。
public enum Currency: String, Codable, Sendable {
    /// 人民币。
    case cny = "CNY"
    /// 日元。
    case jpy = "JPY"
}

/// 从服务器的定点十进制字符串读取的金额。
public struct Money: Equatable, Sendable {
    /// 精确的十进制金额。
    public let decimal: Decimal
    /// 服务器返回的金额原文，供表单回填或显示。
    public let original: String

    /// 解析定点十进制金额。缺失、空串、非法或超出 Decimal 精度的值返回 nil。
    public init?(_ text: String?) {
        guard let text, Self.isFixed(text) else { return nil }
        let locale = Locale(identifier: "en_US_POSIX")
        guard var decimal = Decimal(string: text, locale: locale), decimal.isFinite,
              Self.normalized(text) == Self.normalized(NSDecimalString(&decimal, locale)) else { return nil }
        self.decimal = decimal
        self.original = text
    }

    // 等价于 [+-]?[0-9]+(\.[0-9]+)?。列表每行都要解析金额，正则每次重新编译太慢。
    private static func isFixed(_ text: String) -> Bool {
        var digits = 0, point = false
        for (index, byte) in text.utf8.enumerated() {
            switch byte {
            case 0x30...0x39: digits += 1
            case 0x2B, 0x2D: if index > 0 { return false }
            case 0x2E:
                if point || digits == 0 { return false }
                point = true
                digits = 0
            default: return false
            }
        }
        return digits > 0
    }

    /// 只接受服务器的字符串金额，JSON null 和缺失均返回 nil。
    public init?(json: JSONValue?) {
        self.init(json?.stringValue)
    }

    /// 人民币显示两位小数，日元显示整数；四舍五入只作用于显示。
    public func formatted(as currency: Currency, locale: Locale = Locale(identifier: "zh_CN")) -> String {
        let digits = currency == .cny ? 2 : 0
        let style = Decimal.FormatStyle(locale: locale)
            .precision(.fractionLength(digits))
            .rounded(rule: .toNearestOrAwayFromZero)
        let amount = decimal.formatted(style)
        switch currency {
        case .cny: return "¥" + amount
        case .jpy: return amount + " 円"
        }
    }

    // Decimal(string:) may round an over-precision input instead of rejecting it.
    private static func normalized(_ value: String) -> String {
        let digits = value.drop(while: { $0 == "-" || $0 == "+" })
        let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
        let whole = parts[0].drop(while: { $0 == "0" })
        let fraction = parts.count == 2
            ? String(parts[1].reversed().drop(while: { $0 == "0" }).reversed()) : ""
        let sign = value.hasPrefix("-") && (!whole.isEmpty || !fraction.isEmpty) ? "-" : ""
        return sign + (whole.isEmpty ? "0" : String(whole)) + (fraction.isEmpty ? "" : "." + fraction)
    }
}

extension JSONValue {
    public var moneyValue: Money? { Money(json: self) }

    public var currencyValue: Currency? {
        stringValue.flatMap(Currency.init(rawValue:))
    }
}
