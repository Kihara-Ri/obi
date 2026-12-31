// 按打开时的 revision 编译已有副本的修改，对照 web/src/forms/{record/buildPayload,RecordCorrectionForm,PurchaseForm}。
import Foundation
import ObiCore

public struct RecordChange: Equatable, Sendable {
    public let path: String
    public let body: Data
    public let summary: String

    init(_ path: String, _ payload: JSONValue, _ summary: String) throws {
        self.path = path
        self.body = try payload.sortedKeys.encoded()
        self.summary = summary
        guard body.count <= 50 * 1024 * 1024 else { throw RecordEntryError.bodyTooLarge }
    }
}

public enum RecordChangeError: LocalizedError, Equatable, Sendable {
    case missingRevision, unchanged

    public var errorDescription: String? {
        switch self {
        case .missingRevision: "缺少副本版本，请同步后重试"
        case .unchanged: "没有修改"
        }
    }
}

public enum RecordChanges {
    private static let metadataPath = "/api/records/metadata"
    private static let purchasePath = "/api/records"
    private static var fields: [(String, KeyPath<RecordDraft, String>)] {
        [
            ("title", \.title), ("artist", \.artist), ("version", \.version), ("pressing", \.pressing),
            ("note", \.note), ("noteAlbum", \.noteAlbum), ("storage", \.storage),
        ]
    }

    public static func metadataDirty(record: Record, draft: RecordDraft, photos: [EntryPhoto]) -> Bool {
        !metadataFields(record, draft, photos).isEmpty
    }

    public static func metadata(record: Record, draft: RecordDraft, photos: [EntryPhoto],
                                uploads: [UUID: String] = [:]) throws -> RecordChange {
        let needs = metadataNeeds(draft) + (photos.contains { $0.state == .processing } ? [.photos] : [])
        guard needs.isEmpty else { throw RecordEntryError.incomplete(needs) }
        var fields = metadataFields(record, draft, photos, uploads: uploads)
        let obi = copyObi(draft.obi, draft.releaseInfo)
        if !fields.isEmpty, obi != (record.obi ?? "") { fields["obi"] = .string(obi) }
        return try change(path: metadataPath, record: record, fields: fields, title: "编辑专辑")
    }

    public static func correctionDirty(record: Record, title: String, catalogNumber: String) -> Bool {
        !correctionFields(record, title, catalogNumber).isEmpty
    }

    public static func correction(record: Record, title: String, catalogNumber: String) throws -> RecordChange {
        guard !title.trimmed.isEmpty else { throw RecordEntryError.incomplete([.title]) }
        return try change(path: "/api/records/correction", record: record,
                          fields: correctionFields(record, title, catalogNumber), title: "更正标题和版号")
    }

    public static func purchaseDirty(record: Record, draft: RecordDraft) -> Bool {
        purchaseFields(draft) != purchaseFields(RecordDraft(record: record))
    }

    public static func purchase(record: Record, draft: RecordDraft) throws -> RecordChange {
        let needs = purchaseNeeds(draft)
        guard needs.isEmpty else { throw RecordEntryError.incomplete(needs) }
        guard purchaseDirty(record: record, draft: draft) else { throw RecordChangeError.unchanged }
        let base = RecordDraft(record: record)
        var fields = purchaseFields(draft)
        let changedConversion = draft.price != base.price || draft.currency != base.currency || draft.date != base.date
            || (Money(draft.buyPostage)?.decimal ?? 0) != (Money(base.buyPostage)?.decimal ?? 0)
            || (Money(draft.coupon)?.decimal ?? 0) != (Money(base.coupon)?.decimal ?? 0)
        if changedConversion { fields["actual"] = "" }
        return try change(path: purchasePath, record: record, fields: fields.mapValues(JSONValue.string),
                          title: "编辑买入信息")
    }

    public static func purchaseTarget(path: String, body: Data) -> String? {
        purchaseTarget(path: path, fields: path == purchasePath ? try? JSONValue(data: body) : nil)
    }

    public static func purchaseTarget(path: String, fields json: JSONValue?) -> String? {
        guard path == purchasePath, let json, json["price"] != nil else { return nil }
        return json["id"]?.stringValue
    }

    public static func metadataTarget(path: String, body: Data) -> String? {
        let ours = path == metadataPath || path == "/api/records/correction"
        return metadataTarget(path: path, fields: ours ? try? JSONValue(data: body) : nil)
    }

    public static func metadataTarget(path: String, fields json: JSONValue?) -> String? {
        guard path == metadataPath || path == "/api/records/correction", let json else { return nil }
        return json["id"]?.stringValue
    }

    public static func favorite(recordID: String, liked: Bool) throws -> RecordChange {
        let body = textFields(["recordId": recordID]).with("liked", .bool(liked))
        return try RecordChange("/api/album-favorites", body, liked ? "喜欢专辑" : "取消喜欢")
    }

    private static func change(path: String, record: Record, fields: [String: JSONValue],
                               title: String) throws -> RecordChange {
        guard let id = record.id, let revision = record.revision else { throw RecordChangeError.missingRevision }
        guard !fields.isEmpty else { throw RecordChangeError.unchanged }
        let body = JSONValue.object(fields.map { JSONMember($0.key, $0.value) })
            .withText("id", id).with("revision", .number(String(revision)))
        return try RecordChange(path, body, title + " · " + (record.title ?? "未命名专辑"))
    }

    private static func correctionFields(_ record: Record, _ title: String, _ number: String) -> [String: JSONValue] {
        var fields: [String: JSONValue] = [:]
        if title != record.title, title.trimmed != record.title { fields["title"] = .string(title.trimmed) }
        let original = record.releaseInfo?.catalogNumber ?? ""
        if number != original, number.trimmed != original { fields["catalogNumber"] = .string(number.trimmed) }
        return fields
    }

    private static func purchaseFields(_ draft: RecordDraft) -> [String: String] {
        ["price": draft.price, "currency": draft.currency.rawValue, "date": draft.date, "fees": draft.fees,
         "location": draft.location, "buyPostage": draft.buyPostage, "coupon": draft.coupon]
    }

    private static func metadataFields(_ record: Record, _ draft: RecordDraft, _ photos: [EntryPhoto],
                                       uploads: [UUID: String]? = nil) -> [String: JSONValue] {
        let base = RecordDraft(record: record)
        var patch = [String: JSONValue]()
        for (name, key) in fields where draft[keyPath: key] != base[keyPath: key] {
            patch[name] = .string(draft[keyPath: key])
        }
        func set(_ key: String, _ new: JSONValue?, _ old: JSONValue?) {
            if new?.sortedKeys != old?.sortedKeys { patch[key] = new ?? .null }
        }
        set("releaseInfo", draft.releaseInfo, base.releaseInfo)
        set("cover", draft.cover.map(JSONValue.string), base.cover.map(JSONValue.string))
        set("coverSource", draft.coverSource, base.coverSource)
        let obi = copyObi(draft.obi, draft.releaseInfo)
        if draft.obi != base.obi || obi != copyObi(base.obi, base.releaseInfo) { patch["obi"] = .string(obi) }
        let vinyl = recordMedium(draft.releaseInfo) == .vinyl ? cleanVinyl(draft.vinyl) : nil
        let baseVinyl = recordMedium(base.releaseInfo) == .vinyl ? cleanVinyl(base.vinyl) : nil
        set("vinyl", vinyl, baseVinyl)
        let indexes = photos.compactMap { if case .existing(let index) = $0.state { index } else { nil } }
        let changedPhotos = indexes != Array(0..<max(0, record.photoCount ?? 0))
            || photos.contains { if case .ready = $0.state { true } else { false } }
        if changedPhotos {
            let slots = photos.enumerated().compactMap { index, photo -> (Int, JSONValue)? in
                switch photo.state {
                case .existing(let original): return (index, .number(String(original)))
                case .ready(let bytes):
                    if let ref = uploads?[photo.id] { return (index, textFields(["upload": ref])) }
                    return (index, .string(uploads == nil ? "" : "data:image/jpeg;base64," + bytes.base64EncodedString()))
                case .processing, .failed: return nil
                }
            }
            patch["photos"] = .array(slots.map(\.1))
            set("packaging", remapPackagingPhotos(draft.packaging, entries: slots.map(\.0)), base.packaging)
        } else {
            set("packaging", draft.packaging, base.packaging)
        }
        return patch
    }
}
