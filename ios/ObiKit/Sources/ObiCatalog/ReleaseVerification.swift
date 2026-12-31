// 只更新所选副本的发行资料，对照 web/src/pages/confirmRelease.ts 和 pages/LookupCard.tsx。
import Foundation
import ObiCore
import ObiEntry

public enum ReleaseVerification {
    public static func bind(_ candidate: ReleaseCandidate, details: JSONValue, to record: Record,
                            medium: LookupMedium) throws -> RecordChange {
        let adoption = withLookupMedium(details, medium)
        guard reportedMedium(adoption) != nil else { throw VerificationError.missingMedium }

        // 对齐网页对象展开。缺失的副本证据也会覆盖（移除）候选里的同名字段。
        let evidence = copyEvidence(record.releaseInfo?.json).objectMembers ?? []
        let evidenceKeys = record.releaseInfo == nil ? [] : ["matrix", "extras", "observations", "countryOverride"]
        let existingCode = record.releaseInfo?.barcode
        var release = (copyReleaseInfo(candidate, details: adoption).objectMembers ?? []).filter {
            !evidenceKeys.contains($0.key) && ($0.key != "barcode" || existingCode?.isEmpty != false)
        } + evidence
        if let existingCode, !existingCode.isEmpty { release.append(JSONMember("barcode", .string(existingCode))) }
        let info = JSONValue.object(release)
        let summary = isDigitalReference(info) ? "使用作品资料" : "确认发行版"
        return try catalogRecordChange(record: record, releaseInfo: info, summary: summary)
    }

    public static func markHandled(_ record: Record) throws -> RecordChange {
        let current = (record.releaseInfo?.json.objectMembers ?? []).filter {
            $0.key != "pendingRelease" && $0.key != "manualRelease"
        }
        let next = JSONValue.object(current + [
            JSONMember("pendingRelease", .string("")), JSONMember("manualRelease", .string("1")),
        ])
        return try catalogRecordChange(record: record, releaseInfo: next, summary: "标为无资料")
    }

    public static func target(path: String, body: Data) -> String? {
        target(path: path, fields: path == "/api/records" ? try? JSONValue(data: body) : nil)
    }

    public static func target(path: String, fields body: JSONValue?) -> String? {
        guard path == "/api/records", let body, body["releaseInfo"]?.objectMembers != nil else { return nil }
        return body["id"]?.stringValue
    }
}

public enum VerificationError: LocalizedError {
    case missingMedium

    public var errorDescription: String? { "请选择实物介质" }
}
