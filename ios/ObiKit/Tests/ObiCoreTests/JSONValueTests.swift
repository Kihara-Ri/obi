// 验证 JSON 的有序结构、任意精度及稳定的字节往返。
import Foundation
import ObiCore
import Testing

@Test func wireJSONPreservesMemberOrderAndNumbers() throws {
    let source = #"{"z":900719925474099312345678901234567890123456789,"nested":{"second":1.00000000000000000000000000000000000000001,"first":[null,true,false,"唱片"]},"y":-8.50E+400}"#
    let input = Data(source.utf8)
    let value = try JSONValue(data: input)

    #expect(value.objectMembers?.map(\.key) == ["z", "nested", "y"])
    #expect(value["nested"]?.objectMembers?.map(\.key) == ["second", "first"])
    #expect(value["z"] == .number("900719925474099312345678901234567890123456789"))
    #expect(value["nested"]?["second"] == .number("1.00000000000000000000000000000000000000001"))
    #expect(value["y"] == .number("-8.50E+400"))
    #expect(value["nested"]?["first"]?[0] == .null)
    #expect(value["nested"]?["first"]?[1] == .bool(true))
    #expect(value["nested"]?["first"]?[2] == .bool(false))
    #expect(value["nested"]?["first"]?[3] == .string("唱片"))
    #expect(value["nested"]?["first"]?[-1] == nil)
    #expect(value["nested"]?["first"]?[4] == nil)
    #expect(value["missing"] == nil)

    let encoded = try value.encoded()
    #expect(encoded == input)
    #expect(try value.encoded() == encoded)
    #expect(try JSONValue(data: encoded) == value)
}

@Test func escapedStringsAndDistinctUnicodeKeysRoundTrip() throws {
    let source = #" { "\u0062": "\uD83D\uDCBF\n\t\\\/\"", "\u00E9": 1, "e\u0301": 2, "b": "末尾" } "#
    let value = try JSONValue(data: Data(source.utf8))
    #expect(value.objectMembers?.first?.value == .string("💿\n\t\\/\""))
    #expect(value["b"] == .string("末尾"))
    #expect(value["\u{e9}"] == .number("1"))
    #expect(value["e\u{301}"] == .number("2"))
    #expect(JSONValue.string("\u{e9}") != .string("e\u{301}"))
    #expect(try JSONValue(data: value.encoded()) == value)
    #expect(value != .object(value.objectMembers?.reversed() ?? []))

    let encoder = JSONEncoder()
    let persisted = try encoder.encode(value)
    #expect(try encoder.encode(value) == persisted)
    #expect(try JSONDecoder().decode(JSONValue.self, from: persisted) == value)
}

@Test(arguments: [
    "", "true false", "01", "-.5", "0.", "1e+", "[null,]", #"{"a":1,}"#,
    #"{"a" 1}"#, #""\q""#, #""\uD800""#, "\"raw\nnewline\"",
])
func malformedWireJSONThrows(_ source: String) {
    #expect(throws: JSONValueError.self) { try JSONValue(data: Data(source.utf8)) }
}

@Test func invalidUTF8AndProgrammaticallyInvalidNumericTextThrow() {
    #expect(throws: JSONValueError.self) {
        try JSONValue(data: Data([0x22, 0xFF, 0x22]))
    }
    #expect(throws: JSONValueError.self) {
        try JSONValue(data: Data([0x22, 0xFF, 0x5C, 0x6E, 0x22]))
    }
    #expect(throws: JSONValueError.invalidNumber("NaN")) {
        try JSONValue.number("NaN").encoded()
    }
}

@Test func excessiveJSONNestingThrows() {
    let deep = String(repeating: "[", count: 257) + "null" + String(repeating: "]", count: 257)
    #expect(throws: JSONValueError.nestingLimit) {
        try JSONValue(data: Data(deep.utf8))
    }
}
