// 验证十进制金额解析、原文保留和币种显示。
import Foundation
import ObiCore
import Testing

@Test(arguments: ["220.00", "-19.50", "0", "0.00", "-0.00", "+0004.10", "9007199254740993.01"])
func moneyPreservesOriginalAndDecimal(_ input: String) throws {
    let money = try #require(Money(input))
    #expect(money.original == input)
    #expect(money.decimal == Decimal(string: input, locale: Locale(identifier: "en_US_POSIX")))
}

@Test func moneyDistinguishesMissingFromZero() {
    #expect(Money(nil) == nil)
    #expect(Money("") == nil)
    #expect(Money(json: nil) == nil)
    #expect(Money(json: .null) == nil)
    #expect(Money(json: .number("12.00")) == nil)
    #expect(Money(json: .string("0.00"))?.decimal == .zero)
}

@Test(arguments: [" ", "12yuan", "12,00", "-.", "1e2", "NaN", "123456789012345678901234567890123456789123.01"])
func moneyRejectsInvalidOrInexactAmounts(_ input: String) {
    #expect(Money(input) == nil)
}

@Test func moneyFormatsWithoutChangingItsValue() throws {
    let locale = Locale(identifier: "zh_CN")
    let amount = try #require(Money("1234.50"))
    #expect(amount.formatted(as: .cny, locale: locale) == "¥1,234.50")
    #expect(amount.formatted(as: .jpy, locale: locale) == "1,235 円")
    #expect(amount.original == "1234.50")
    #expect(amount.decimal == Decimal(string: "1234.50"))
    #expect(Money("-19.50")?.formatted(as: .jpy, locale: locale) == "-20 円")
    #expect(Money("-19.50")?.formatted(as: .cny, locale: locale) == "¥-19.50")
    #expect(Money("9007199254740993.01")?.formatted(as: .cny, locale: locale) == "¥9,007,199,254,740,993.01")
}

@Test func moneyKeepsStrictFixedPointFormat() {
    for good in ["0", "12", "-3.50", "+7", "007.10"] { #expect(Money(good) != nil, "\(good)") }
    for bad in ["", "+", "-", ".", ".5", "5.", "1.2.3", "1e3", "1,000", " 1", "1 ", "--1", "1-", "１２", "¥1"] {
        #expect(Money(bad) == nil, "\(bad)")
    }
}
