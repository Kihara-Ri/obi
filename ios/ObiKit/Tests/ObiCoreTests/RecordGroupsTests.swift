// 验证六个副本分组、组内行序，以及关闭跨境流通后的收藏入口。
import Foundation
import ObiCore
import Testing

@Test func recordGroupsFollowTheWebStatusMapping() throws {
    let source = """
    [{"id":"d1","status":"domestic","listed":true},{"id":"t","status":"transit"},
     {"id":"o","status":"overseas","listed":true},{"id":"w","status":"shipping"},
     {"id":"d2","status":"domestic"},{"id":"s","status":"sold"},{"id":"x","status":"trash"},
     {"id":"unknown","status":"selling"},{"id":"missing"},{"id":"invalid","status":false}]
    """
    let json = try JSONValue(data: Data(source.utf8))
    let rows = try #require(json.arrayValues)
    let groups = RecordGroups(records: rows)
    let expected: [ShelfGroup: [String]] = [
        .domestic: ["d1", "d2"], .overseas: ["o"], .transit: ["t"],
        .shipping: ["w"], .sold: ["s"], .trash: ["x"],
    ]
    for group in ShelfGroup.allCases {
        #expect(groups[group].compactMap(\.id) == expected[group])
        #expect(groups.count(in: group) == expected[group]?.count)
    }
    #expect(groups.domesticShelf(circulationEnabled: true).compactMap(\.id) == ["d1", "d2"])
    #expect(groups.domesticShelf(circulationEnabled: false).compactMap(\.id) == ["d1", "t", "o", "d2"])
    #expect(groups.inventoryCount(circulationEnabled: true) == 3)
    #expect(groups.inventoryCount(circulationEnabled: false) == 4)
    #expect(Record(rows[7]).status == .other("selling"))

    let empty = RecordGroups(records: [])
    #expect(ShelfGroup.allCases.allSatisfy { empty.count(in: $0) == 0 })
}
