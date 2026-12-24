// 汇率的 SQLite 读写和内存缓存，提交成功后再发布新值。
import Foundation
import ObiCore

/// 已取到的汇率与每个日期的核对结果，随账本库保存。
final class RateCache {
    private(set) var values: [String: String] = [:]
    private(set) var checks: [String: LocalRow] = [:]
    var retryAt = 0
    var error = ""
    var generation = 0
    private let db: LocalDatabase

    init(db: LocalDatabase) throws {
        self.db = db
        for row in try db.run("SELECT day, data FROM quotes") {
            guard let key = row[0].text, let data = row[1].text, let json = try? JSONValue(data: Data(data.utf8)) else { continue }
            if key.hasPrefix("check:") { checks[String(key.dropFirst(6))] = LocalRow(json) } else { values[key] = json.stringValue }
        }
    }

    func save(values new: [String: String], checks newChecks: [String: LocalRow]) throws {
        try db.transaction {
            for (day, rate) in new { try put(day, .string(rate)) }
            for (day, check) in newChecks { try put("check:" + day, check.json) }
        }
        values.merge(new) { $1 }
        checks.merge(newChecks) { $1 }
        generation += 1
    }

    private func put(_ key: String, _ value: JSONValue) throws {
        try db.run("INSERT OR REPLACE INTO quotes VALUES(?,?)", .text(key), .text(LocalStore.encode(value)))
    }
}
