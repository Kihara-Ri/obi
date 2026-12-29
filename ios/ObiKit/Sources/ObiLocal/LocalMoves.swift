// 单据上看不出的流转步骤：手动调库、移除、撤销过的退款和签收。对照 domain_copy_moves.py。
// 留在本机的副本从断开时带来的步骤接着往下推，之前的操作记录只留了最近一百条，不能重算。
import Foundation
import ObiCore

extension LocalStore {
    private static let moveKinds = ["to_overseas": "overseas", "to_domestic": "domestic", "delete": "trash"]
    private static let moveUndos = ["undo_to_overseas": "overseas", "undo_to_domestic": "domestic", "restore": "trash"]
    private static let reverted = ["销售 undo_refund", "运输 undo_arrive"]

    static func movesSeed(_ snapshot: LedgerSnapshot, after last: Int) -> JSONValue {
        let rows = snapshot.records.compactMap { row in
            row["moves"].flatMap { moves in row["id"]?.stringValue.map { JSONMember($0, moves) } }
        }
        return LocalRow(dictionaryLiteral: ("audit", .int(last)), ("moves", .object(rows))).json
    }

    func attachMoves(_ records: inout [LocalRow]) throws {
        let seed = try local("moves-seed")
        var found: [String: [LocalRow]] = [:]
        for member in seed?["moves"]?.objectMembers ?? [] { found[member.key] = member.value.arrayValues?.compactMap { LocalRow($0) } ?? [] }
        let actions = Array(Self.moveKinds.keys) + Array(Self.moveUndos.keys) + Self.reverted
        for (at, action, data) in try events(actions, after: seed?["audit"]?.intValue ?? 0) {
            guard let event = LocalRow(try JSONValue(data: Data(data.utf8))) else { continue }
            if let kind = Self.moveKinds[action] {
                found[event.id, default: []].append(["kind": .string(kind), "at": .string(at)])
            } else if let kind = Self.moveUndos[action] {
                if let index = found[event.id]?.lastIndex(where: { $0.text("kind") == kind && !$0["undone"].truthy }) {
                    found[event.id]?[index]["undone"] = .bool(true)
                }
            } else if let before = LocalRow(event["before"]) {
                let arrived = before.has("arrivedDate"), date = before.text(arrived ? "arrivedDate" : "refundDate")
                let kind = arrived ? "arrived" : before.status == "returned" ? "returned" : "refunded"
                for item in before[rows: "items"] {
                    found[item.text("recordId"), default: []].append(["kind": .string(kind), "at": .string(date.isEmpty ? at : date),
                                                                      "undone": .bool(true), "of": .string(before.id)])
                }
            }
        }
        for index in records.indices { records[index][rows: "moves"] = found[records[index].id] ?? [] }
        for index in records.indices where !records[index]["moves"].truthy { records[index].remove("moves") }
    }
}
