// 流转记录：与网页共用 contracts/copy-history.json。每步写成「日期 标题｜明细」，! 已撤销，> 接下来，* 现在这一步。
import Foundation
import ObiCore
import ObiTrade
import Testing

private func cases() throws -> [JSONValue] {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../../contracts/copy-history.json").standardizedFileURL
    return try #require(try JSONValue(data: Data(contentsOf: url)).arrayValues)
}

private func history(_ entry: JSONValue) throws -> CopyHistory {
    CopyHistory(record: Record(try #require(entry["record"])),
                sales: (entry["sales"]?.arrayValues ?? []).map(Sale.init),
                shipments: (entry["shipments"]?.arrayValues ?? []).map(Shipment.init),
                acquisition: entry["modules"]?["acquisition"]?.boolValue == true, trading: entry["modules"]?["trading"]?.boolValue == true)
}

@Test func copyHistoryMatchesWeb() throws {
    let all = try cases()
    #expect(!all.isEmpty)
    for entry in all {
        let name = Comment(rawValue: entry["name"]?.stringValue ?? ""), result = try history(entry), now = result.current
        #expect(entry["expected"]?["now"]?.stringValue == "\(now?.date ?? "") \(now?.brief ?? "")", name)
        let groups = entry["expected"]?["groups"]?.arrayValues ?? []
        #expect(result.groups.map(\.title) == groups.compactMap { $0["title"]?.stringValue }, name)
        #expect(result.groups.map(\.note) == groups.compactMap { $0["note"]?.stringValue }, name)
        for (group, expected) in zip(result.groups, groups) {
            let lines = group.steps.map { step in
                (step == now ? "*" : "") + (step.undone ? "!" : "") + (step.next ? ">" : "") + step.date + " " + step.title
                    + "｜" + step.details.joined(separator: " · ")
            }
            #expect(lines == expected["steps"]?.arrayValues?.compactMap(\.stringValue), name)
        }
    }
}

@Test func copyHistoryStepsOpenTheirDocuments() throws {
    let groups = try history(try #require(cases().first)).groups
    #expect(groups[0].steps[1].source == .shipment("p"))
    #expect(groups[1].steps[0].source == .sale("a"))
}
