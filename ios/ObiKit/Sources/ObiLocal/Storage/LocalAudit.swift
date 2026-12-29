// 本机操作记录的导入、近期记录与上架顺序查询。
import Foundation
import ObiCore

extension LocalStore {
    func recentAudit(_ limit: Int = 100) throws -> [JSONValue] {
        try db.run("SELECT id, at, action, data FROM audit ORDER BY id DESC LIMIT ?", .int(limit)).reversed().map { row in
            LocalRow(dictionaryLiteral: ("id", .int(row[0].int ?? 0)), ("at", .string(row[1].text ?? "")),
                     ("action", .string(row[2].text ?? "")), ("data", .string(row[3].text ?? ""))).json
        }
    }

    func importAudit(_ events: [JSONValue]) throws {
        for event in events {
            guard let id = event["id"]?.intValue else { continue }
            try db.run("INSERT OR IGNORE INTO audit(id,at,action,data) VALUES(?,?,?,?)", .int(id),
                             .text(event["at"]?.stringValue ?? ""), .text(event["action"]?.stringValue ?? ""),
                             .text(event["data"]?.stringValue ?? "{}"))
        }
    }

    func listingEvents(after id: Int) throws -> [(id: Int, at: String, data: String)] {
        try db.run("SELECT id, at, data FROM audit WHERE action='list' AND id>? ORDER BY id DESC",
                   .int(id)).compactMap { row in
            guard let id = row[0].int, let at = row[1].text, let data = row[2].text else { return nil }
            return (id, at, data)
        }
    }

    func events(_ actions: [String], after id: Int) throws -> [(at: String, action: String, data: String)] {
        try db.run("SELECT at, action, data FROM audit WHERE id>? ORDER BY id", .int(id)).compactMap { row in
            guard let at = row[0].text, let action = row[1].text, let data = row[2].text, actions.contains(action) else { return nil }
            return (at, action, data)
        }
    }
}
