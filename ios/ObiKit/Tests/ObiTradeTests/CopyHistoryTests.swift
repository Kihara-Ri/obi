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
                    + "｜" + step.details.joined(separator: "　")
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

@Test func historyUsesOneScaleAcrossSales() throws {
    let groups = try history(try #require(cases().first)).groups
    let gaps = HistoryInterval.timeline(groups, today: "2026-12-24")
    #expect(gaps[0][0] == nil)
    #expect(abs((gaps[0][1]?.length ?? 0) - 112) < 0.0001)
    #expect(gaps[0][2]?.label == "路上 11 天")
    #expect(gaps[1][0]?.label == "到国内后 4 天")
    #expect(gaps[1][0]?.length == 4 * (112.0 / 97))
    #expect((gaps.last?.last ?? nil)?.days == 3)
    let long = HistoryInterval.timeline(groups, today: "2027-12-21")
    #expect(abs(((long.last?.last ?? nil)?.length ?? 0) - 112) < 0.0001)
    #expect(abs((long[0][2]?.length ?? 0) - 112.0 * 11 / 365) < 0.0001)
}

@Test func openStagesWaitFromTheirOwnDates() throws {
    let source = try cases()
    let waiting = try source.flatMap { try history($0).groups.flatMap(\.steps).filter(\.next) }
    #expect(waiting.map(\.waitingSince) == ["2026-12-21", "2026-09-01", "2026-10-02", "2026-12-01", "2026-12-02"])
    let sent = try #require(waiting.first)
    #expect(sent.date.isEmpty)
    let groups = try history(source[0]).groups
    func waitingGap(_ today: String) -> HistoryInterval? {
        HistoryInterval.timeline(groups, today: today).last?.last ?? nil
    }
    #expect(waitingGap("2026-12-20") == nil)
    #expect(waitingGap("2026-12-21")?.label == "今天开始")
    #expect(waitingGap("2026-12-21")?.length == 0)
    #expect(waitingGap("2026-12-24")?.label == "已等 3 天")
    #expect(waitingGap("2027-01-01")?.length == 11 * (112.0 / 97))
}

@Test func durationEndsAtSaleAndRestartsFromPurchaseWhenReturned() throws {
    let sample = try #require(cases().first)
    let sold = try history(sample)
    let record = Record(try #require(sample["record"]))
    let total = HoldingDuration(record: record, history: sold, today: "2027-01-02")
    #expect(total?.sale == "2026-12-20")
    #expect(total?.days == 127)
    let stock = Record(try JSONValue(data: Data(#"{"id":"r","date":"2026-08-15","status":"domestic"}"#.utf8)))
    let returned = CopyHistory(record: stock, sales: [Sale(try #require(sample["sales"]?.arrayValues?.last))],
                               shipments: [], acquisition: true, trading: true)
    #expect(HoldingDuration(record: stock, history: returned, today: "2026-12-20")?.days == 127)
    #expect(HoldingDuration(record: stock, history: returned, today: "2026-12-21")?.days == 128)
    #expect(HoldingDuration(record: stock, history: returned, today: "2026-08-14") == nil)
}
