// 本机操作队列依照写入顺序读取，保存首次发送的正文供断线重试。
import Foundation

extension LocalStore {
    var changes: Int { db.changes }

    func transaction<Value>(_ body: () throws -> Value) throws -> Value {
        try db.transaction(body)
    }

    func pendingCount() throws -> Int {
        try db.run("SELECT COUNT(*) FROM operations WHERE merged=0").first?[0].int ?? 0
    }

    func nextPending() throws -> (key: String, path: String, body: Data, at: Int, sent: Data?)? {
        let sql = "SELECT key, path, body, at, sent FROM operations WHERE merged=0 ORDER BY seq LIMIT 1"
        guard let row = try db.run(sql).first, let key = row[0].text, let path = row[1].text,
              let body = row[2].data, let at = row[3].int else { return nil }
        return (key, path, body, at, row[4].data)
    }

    func saveSentBody(_ body: Data, for key: String) throws {
        try db.run("UPDATE operations SET sent=? WHERE key=?", .blob(body), .text(key))
    }

    func markMerged(_ key: String) throws {
        try db.run("UPDATE operations SET merged=1 WHERE key=?", .text(key))
    }

    func reopenMerged(_ keys: [String]) throws -> [String] {
        try keys.filter { key in
            guard try db.run("SELECT 1 FROM operations WHERE key=? AND merged=1", .text(key)).first != nil else { return false }
            try db.run("UPDATE operations SET merged=0, sent=NULL WHERE key=?", .text(key))
            return true
        }
    }
}
