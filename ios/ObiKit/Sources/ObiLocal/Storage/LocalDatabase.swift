// 系统 SQLite 的最小封装，只在本机账本的 actor 内使用。表结构与服务器的账本一致。
import Foundation
import SQLite3

private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

enum SQLValue {
    case text(String), blob(Data), int(Int), null

    var text: String? { if case .text(let value) = self { value } else { nil } }
    var data: Data? { if case .blob(let value) = self { value } else { nil } }
    var int: Int? { if case .int(let value) = self { value } else { nil } }
}

struct LocalDatabaseError: LocalizedError {
    let message: String
    var errorDescription: String? { "本机账本读写失败：\(message)" }
}

final class LocalDatabase {
    private var handle: OpaquePointer?
    private var statements: [String: OpaquePointer] = [:]

    init(file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // 锁屏后仍可能在后台写入，文件保护等级与其余账本文件相同。
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FILEPROTECTION_COMPLETEUNTILFIRSTUSERAUTHENTICATION
        guard sqlite3_open_v2(file.path, &handle, flags, nil) == SQLITE_OK else {
            let error = failure()
            sqlite3_close_v2(handle)
            handle = nil
            throw error
        }
        sqlite3_busy_timeout(handle, 10_000)
        try script("PRAGMA synchronous=FULL")
    }

    deinit {
        for statement in statements.values { sqlite3_finalize(statement) }
        sqlite3_close_v2(handle)
    }

    /// 打开以来改动过的行数，用来判断派生状态是否过期。
    var changes: Int { Int(sqlite3_total_changes64(handle)) }

    func script(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw failure() }
    }

    @discardableResult
    func run(_ sql: String, _ values: SQLValue...) throws -> [[SQLValue]] {
        let statement = try prepare(sql)
        defer { sqlite3_reset(statement); sqlite3_clear_bindings(statement) }
        for (index, value) in values.enumerated() {
            let slot = Int32(index + 1)
            let code = switch value {
            case .text(let text): sqlite3_bind_text(statement, slot, text, Int32(text.utf8.count), transient)
            case .blob(let data): data.withUnsafeBytes { bytes in
                bytes.isEmpty ? sqlite3_bind_zeroblob(statement, slot, 0)
                    : sqlite3_bind_blob64(statement, slot, bytes.baseAddress, UInt64(bytes.count), transient)
            }
            case .int(let number): sqlite3_bind_int64(statement, slot, Int64(number))
            case .null: sqlite3_bind_null(statement, slot)
            }
            guard code == SQLITE_OK else { throw failure() }
        }
        var rows: [[SQLValue]] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: rows.append((0..<sqlite3_column_count(statement)).map { column(statement, $0) })
            case SQLITE_DONE: return rows
            default: throw failure()
            }
        }
    }

    /// 出错整体回滚，账本保持原样。
    func transaction<Value>(_ body: () throws -> Value) throws -> Value {
        try script("BEGIN IMMEDIATE")
        do {
            let value = try body()
            try script("COMMIT")
            return value
        } catch {
            try? script("ROLLBACK")
            throw error
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        if let statement = statements[sql] { return statement }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw failure() }
        statements[sql] = statement
        return statement
    }

    private func column(_ statement: OpaquePointer, _ index: Int32) -> SQLValue {
        switch sqlite3_column_type(statement, index) {
        case SQLITE_INTEGER: return .int(Int(sqlite3_column_int64(statement, index)))
        case SQLITE_NULL: return .null
        case SQLITE_BLOB:
            let count = Int(sqlite3_column_bytes(statement, index))
            guard count > 0, let bytes = sqlite3_column_blob(statement, index) else { return .blob(Data()) }
            return .blob(Data(bytes: bytes, count: count))
        default:
            let count = Int(sqlite3_column_bytes(statement, index))
            guard let bytes = sqlite3_column_text(statement, index) else { return .text("") }
            return .text(String(decoding: UnsafeBufferPointer(start: bytes, count: count), as: UTF8.self))
        }
    }

    private func failure() -> LocalDatabaseError {
        LocalDatabaseError(message: handle.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "无法打开")
    }
}
