// 版本核对沿用录入的有序写请求，对照 web/src/pages/confirmRelease.ts。
import ObiCore

package func catalogRecordChange(record: Record, releaseInfo: JSONValue, summary: String) throws -> RecordChange {
    guard let id = record.id, let revision = record.revision else { throw RecordChangeError.missingRevision }
    return try RecordChange("/api/records", .object([
        JSONMember("id", .string(id)), JSONMember("releaseInfo", releaseInfo),
        JSONMember("revision", .number(String(revision))),
    ]), summary)
}
