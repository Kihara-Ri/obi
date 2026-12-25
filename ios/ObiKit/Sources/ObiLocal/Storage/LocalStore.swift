// 本机账本的行、设置、审计与操作日志。写入都在一次事务内完成，对照 storage.py 的 Store。
import CryptoKit
import Foundation
import ObiCore

/// 可注入的时钟，测试用固定时刻核对与服务器的结果。
struct LocalClock: Sendable {
    var now: @Sendable () -> Date = { Date() }
    var zone: TimeZone = .current

    var today: String { String(stamp.prefix(10)) }
    /// 与服务器一样用不带时区的当地时间，精确到秒。
    var stamp: String { stamp(now()) }

    func stamp(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let part = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d",
                      part.year!, part.month!, part.day!, part.hour!, part.minute!, part.second!)
    }
}

final class LocalStore {
    enum Table: String, CaseIterable { case records, sales, shipments }

    let db: LocalDatabase
    let files: LocalFiles
    let clock: LocalClock
    /// 离线操作真正发生的时刻，只影响入库时间与操作记录，汇率和日期校验仍按现在算。
    private var moment: Date?
    let rates: RateCache
    /// 当前操作标识。同一标识在服务器上推导出相同的编号，连接后重放才能对上（D-074）。
    private var operation: (key: String, issued: Int)?

    init(directory: URL, clock: LocalClock) throws {
        db = try LocalDatabase(file: directory.appending(path: "ledger.sqlite3"))
        files = LocalFiles(directory: directory)
        self.clock = clock
        try db.script("""
            CREATE TABLE IF NOT EXISTS records(id TEXT PRIMARY KEY, data TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS sales(id TEXT PRIMARY KEY, data TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS shipments(id TEXT PRIMARY KEY, data TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS audit(id INTEGER PRIMARY KEY, at TEXT, action TEXT, data TEXT);
            CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, data TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS local(key TEXT PRIMARY KEY, data TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS quotes(day TEXT PRIMARY KEY, data TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS operations(seq INTEGER PRIMARY KEY AUTOINCREMENT, key TEXT UNIQUE NOT NULL,
                path TEXT NOT NULL, body BLOB NOT NULL, at INTEGER NOT NULL,
                response BLOB NOT NULL, merged INTEGER NOT NULL DEFAULT 0, sent BLOB);
            """)
        rates = try RateCache(db: db)
    }

    /// 执行一次写操作：业务变更、回执与操作日志同时提交，重复的标识直接返回原回执。
    /// `at` 是操作发生的时刻，与服务器的 `Operation-Time` 相同。
    func write(key: String, path: String, body: Data, at: Int? = nil, _ change: () throws -> JSONValue) throws -> Data {
        if let saved = try receipt(key, path: path, body: body) { return saved }
        operation = (key, 0)
        moment = at.map { Date(timeIntervalSince1970: TimeInterval($0)) }.flatMap { $0 <= clock.now() ? $0 : nil }
        defer { operation = nil; moment = nil }
        return try db.transaction {
            let response = try change().encoded()
            try db.run("INSERT INTO operations(key,path,body,at,response) VALUES(?,?,?,?,?)",
                       .text(key), .text(path), .blob(body), .int(Int((moment ?? clock.now()).timeIntervalSince1970)),
                       .blob(response))
            return response
        }
    }

    var stamp: String { clock.stamp(moment ?? clock.now()) }

    func receipt(_ key: String, path: String, body: Data) throws -> Data? {
        guard let row = try db.run("SELECT path, body, response FROM operations WHERE key=?", .text(key)).first
        else { return nil }
        guard row[0].text == path, row[1].data == body else {
            throw LocalRuleError(status: 422, message: "同一操作标识对应了不同的请求")
        }
        return row[2].data
    }

    func newID() -> String {
        guard let current = operation else { return UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }
        operation = (current.key, current.issued + 1)
        return Self.derivedID(current.key, current.issued)
    }

    /// 由操作标识推导的第 `index` 个编号，算法与 op_receipt.next_id 相同。
    static func derivedID(_ key: String, _ index: Int) -> String {
        SHA256.hash(data: Data("\(key):\(index)".utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    func rows(_ table: Table) throws -> [LocalRow] {
        let order = table == .records ? " ORDER BY rowid" : ""
        return try db.run("SELECT data FROM \(table.rawValue)\(order)").compactMap { try Self.row($0[0]) }
    }

    func find(_ table: Table, _ id: String) throws -> LocalRow? {
        try db.run("SELECT data FROM \(table.rawValue) WHERE id=?", .text(id)).first.flatMap { try Self.row($0[0]) }
    }

    func get(_ table: Table, _ id: JSONValue?) throws -> LocalRow {
        guard let id = id?.stringValue, let row = try find(table, id) else { throw LocalRuleError.missing }
        return row
    }

    func put(_ table: Table, _ row: LocalRow) throws {
        // 副本原地更新以保持行序，销售与运输沿用服务器的「替换后移到末尾」。
        let sql = table == .records
            ? "INSERT INTO records(id,data) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET data=excluded.data"
            : "INSERT OR REPLACE INTO \(table.rawValue)(id,data) VALUES(?,?)"
        try db.run(sql, .text(row.id), .text(Self.encode(row.json)))
    }

    func audit(_ action: String, _ data: LocalRow) throws {
        try db.run("INSERT INTO audit(at,action,data) VALUES(?,?,?)",
                   .text(stamp), .text(action), .text(Self.encode(data.json)))
    }

    /// 某张副本最近一次该操作之前的样子，供撤销核对。
    func lastAudit(_ action: String, _ id: String) throws -> LocalRow? {
        for row in try db.run("SELECT data FROM audit WHERE action=? ORDER BY id DESC LIMIT 500", .text(action)) {
            if let event = try Self.row(row[0]), event.id == id { return LocalRow(event["before"]) }
        }
        return nil
    }

    func meta(_ key: String) throws -> JSONValue? { try value("meta", key) }
    func setMeta(_ key: String, _ value: JSONValue?) throws { try set("meta", key, value) }
    /// 只属于这台手机的状态，不进备份也不参与合并。
    func local(_ key: String) throws -> JSONValue? { try value("local", key) }
    func setLocal(_ key: String, _ value: JSONValue?) throws { try set("local", key, value) }

    func modules() throws -> LocalRow {
        guard let saved = try meta("modules-v1") else {
            return ["acquisition": .bool(true), "trading": .bool(true), "circulation": .bool(true), "showcase": .bool(false)]
        }
        return try SettingRules.modules(saved)
    }

    func requireModule(_ name: String) throws {
        let labels = ["acquisition": "购入记录", "trading": "二手交易", "circulation": "海外周转", "showcase": "收藏展示"]
        try ensure(modules()[name]?.boolValue == true, "请先在设置中启用「\(labels[name]!)」模块")
    }

    private func value(_ table: String, _ key: String) throws -> JSONValue? {
        try db.run("SELECT data FROM \(table) WHERE key=?", .text(key)).first?[0].text.map { try JSONValue(data: Data($0.utf8)) }
    }

    private func set(_ table: String, _ key: String, _ value: JSONValue?) throws {
        guard let value else { try db.run("DELETE FROM \(table) WHERE key=?", .text(key)); return }
        try db.run("INSERT OR REPLACE INTO \(table) VALUES(?,?)", .text(key), .text(Self.encode(value)))
    }

    static func encode(_ json: JSONValue) throws -> String { String(decoding: try json.encoded(), as: UTF8.self) }
    private static func row(_ value: SQLValue) throws -> LocalRow? {
        try value.text.flatMap { LocalRow(try JSONValue(data: Data($0.utf8))) }
    }
}

extension LocalRow: ExpressibleByDictionaryLiteral {
    init(dictionaryLiteral elements: (String, JSONValue)...) { self.init(elements.map { JSONMember($0.0, $0.1) }) }
}
