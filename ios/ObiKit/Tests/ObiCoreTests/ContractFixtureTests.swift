// 用服务器样本库生成的 sync-sequence.json 逐步拼装，断言每步三张表与服务器 /api/state 逐字段相同。
import Foundation
import Testing
@testable import ObiCore

@Test func serverSequenceRebuildsServerStateAtEveryStep() throws {
    let url = try #require(Bundle.module.url(forResource: "sync-sequence", withExtension: "json",
                                              subdirectory: "Fixtures"))
    let fixture = try JSONValue(data: Data(contentsOf: url))
    guard case .array(let steps)? = fixture["steps"] else { Issue.record("样例缺少 steps"); return }
    #expect(steps.count >= 9)

    var snapshot = LedgerSnapshot()
    for step in steps {
        let name = step["name"].map { "\($0)" } ?? "?"
        let changes = try SyncChanges(json: try #require(step["changes"]))
        try snapshot.apply(changes)
        for table in LedgerTable.allCases {
            guard case .array(let expected)? = step["expected"]?[table.rawValue] else {
                Issue.record("\(name) 缺少 \(table.rawValue) 期望值"); continue
            }
            #expect(snapshot.rows(in: table) == expected, "\(name) · \(table.rawValue) 与服务器不一致")
        }
        #expect(snapshot.cursor == changes.cursor)

        // 本地副本落盘再读回后仍逐字段相同（后续 App 会把快照存成文件）。
        let reloaded = try JSONDecoder().decode(LedgerSnapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(reloaded == snapshot, "\(name) 快照落盘往返后不一致")
    }
}
