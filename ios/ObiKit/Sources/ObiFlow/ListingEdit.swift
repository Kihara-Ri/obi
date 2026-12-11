// 编辑上架信息的原文与请求契约，对照 web/src/forms/ListingForm.tsx 和 POST /api/listing/details。
import Foundation
import ObiCore

public struct ListingEdit: Equatable, Sendable {
    public let channel: String
    public let url: String

    public init(channel: String, url: String) {
        self.channel = channel
        self.url = url
    }

    public init(record: Record) {
        let details = ListingDetails(record)
        self.init(channel: details.channel, url: details.url)
    }

    public func differs(from record: Record) -> Bool { self != Self(record: record) }
}

public extension FlowPayload {
    /// 仅发送表单打开时的修订号和可编辑字段，上架时间由服务器沿用。
    static func editListing(record: Record, draft: ListingEdit) throws -> FlowRequest {
        guard ListingDetails(record).canEdit, let id = record.id,
              let revision = record.json["revision"], let value = revision.intValue, value >= 0 else {
            throw FlowValidationError(.copies, "专辑已变更，请重新选择")
        }
        let channel = draft.channel.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = draft.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard channel.unicodeScalars.count <= 100, url.unicodeScalars.count <= 2000 else {
            throw FlowValidationError(.copies, "上架资料过长")
        }
        let entry = JSONValue.object([
            .init("channel", .string(draft.channel)), .init("id", .string(id)),
            .init("revision", .number(String(value))), .init("url", .string(draft.url)),
        ])
        let body = JSONValue.object([.init("entries", .array([entry])), .init("mode", .string("edit"))])
        return ("/api/listing/details", try body.encoded(), "编辑上架信息")
    }
}
