// 委托清单按状态分段，对照 web/tests/reserve-sections.test.mjs。
import ObiCore
import ObiReserve
import Testing

@Test func reserveSectionsSplitByStatusKeepingOrder() throws {
    func item(_ id: String, _ status: String, _ record: String?) throws -> ReserveItem {
        return try #require(ReserveItem(.object([
            .init("id", .string(id)), .init("status", .string(status)), .init("title", .string(id)),
            .init("recordId", record.map(JSONValue.string) ?? .null),
        ])))
    }
    let sections = try ReserveSections([item("a", "delivered", "r0"), item("b", "wanted", nil),
                                        item("c", "found", "r1"), item("d", "found", nil), item("e", "wanted", nil)],
                                       records: [])
    #expect(sections.wanted.map(\.id) == ["b", "e"])
    #expect(sections.found.map(\.id) == ["c", "d"])
    #expect(sections.delivered.map(\.id) == ["a"])
    #expect(sections.foundNote == "1 张待入库")
}
