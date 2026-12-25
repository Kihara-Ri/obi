// 副本的新增、编辑、照片与资料更正。对照 storage.py 的 save、correct_record_metadata。
import Foundation
import ObiCore

extension LocalStore {
    private static let kept = ["id", "status", "sourceId", "original", "saleId", "shipmentId", "label", "previousStatus",
                               "createdAt", "listed", "listingChannel", "listingUrl", "listingPreparation"]

    func saveRecords(_ body: LocalRow, metadataOnly: Bool) throws -> JSONValue {
        if metadataOnly {
            try ensure(body["id"].truthy && body.has("revision"), "编辑专辑需要现有记录与版本号")
            try ensure(body.keys.subtracting(RecordRules.metadataFields + ["id", "revision", "photos"]).isEmpty,
                       "编辑专辑仅保存资料和照片；买入信息请在管理中修改")
        }
        var items = body.has("items") ? body[rows: "items"] : [body]
        try ensure(1...500 ~= items.count, "一次可录入 1–500 张专辑")
        if body.has("batchFees") {
            let weights = try items.map { item in
                guard body.text("allocation") == "price" else { return Decimal(1) }
                let price = try LocalMoney.optional(item["price"], "买入金额") ?? 0
                return price == 0 ? 1 : price
            }
            let shares = try LocalMoney.allocate(LocalMoney.required(body["batchFees"], "整批额外费用"), weights)
            for index in items.indices { items[index]["fees"] = .string(shares[index]) }
        }
        let modules = try meta("modules-v1").map { try SettingRules.modules($0) }
        let ids = try items.map { try save($0, modules: modules, metadataOnly: metadataOnly) }
        try reconcileAlbums()
        guard metadataOnly, let saved = try find(.records, ids[0]) else {
            return LocalRow(dictionaryLiteral: ("ids", .strings(ids))).json
        }
        let affected = try rows(.records).filter {
            $0.id == saved.id || body.has("noteAlbum") && Self.sameAlbum($0, saved)
        }
        let fields = Set(RecordRules.metadataFields + ["id", "revision", "photoCount", "photoRevision"])
        return LocalRow(dictionaryLiteral: ("ids", .strings(ids)), ("audit", .array(try recentAudit())),
                        ("records", .array(affected.map { .object($0.members.filter { fields.contains($0.key) }) }))).json
    }

    private static func sameAlbum(_ a: LocalRow, _ b: LocalRow) -> Bool {
        a.text("title").same(b.text("title")) && a.text("artist").same(b.text("artist"))
    }

    private func save(_ raw: LocalRow, modules: LocalRow?, metadataOnly: Bool) throws -> String {
        var item = raw
        let old = raw["id"].truthy ? try get(.records, raw["id"]) : nil
        if case .object = item["releaseInfo"] {
            item["releaseInfo"] = try ReleaseRules.prepare(item["releaseInfo"]!, previous: LocalRow(old?["releaseInfo"]) ?? [:]).json
        }
        try RecordRules.checkNeeds(item, previous: old, acquisition: modules?["acquisition"]?.boolValue ?? true,
                                   metadataOnly: metadataOnly)
        let photos = item["photos"], draft = item["purchaseDraft"]
        item.remove("photos", "photoCount", "purchaseDraft")
        if let cover = item["cover"]?.stringValue { item["cover"] = .string(try files.stash(cover)) }
        var row: LocalRow
        if let old {
            try ensure(item["revision"] == old["revision"], "记录已变更，请关闭详情并重新打开")
            var merged = old
            merged.merge(item)
            row = try RecordRules.clean(merged)
            for key in Self.kept + ["editionEvidence", "manufacturedIn", "salesCopy"] { row[key] = old[key] }
            row["revision"] = .int(old.revision + 1)
            try audit("修改专辑", ["id": .string(row.id), "before": old.json])
        } else {
            row = try create(item, modules: modules, draft: draft)
        }
        try applyPhotos(photos, to: &row, old: old, explicitPackaging: item.has("packaging"))
        try put(.records, row)
        if old != nil, item.has("noteAlbum") { try shareAlbumNote(row) }
        return row.id
    }

    private func create(_ item: LocalRow, modules: LocalRow?, draft: JSONValue?) throws -> LocalRow {
        let domesticOnly = modules.map { $0["circulation"] != .bool(true) } ?? false
        var input = item
        if domesticOnly, !input.has("currency") { input["currency"] = .string("CNY") }
        var row = try RecordRules.clean(input)
        var status = ["overseas", "domestic"].contains(row.status) ? row.status
            : row.text("currency") == "CNY" ? "domestic" : "overseas"
        if domesticOnly {
            try ensure(item.status != "overseas", "请先在设置中启用「海外周转」模块")
            status = "domestic"
        }
        row.merge(["id": .string(newID()), "status": .string(status), "revision": .int(1), "createdAt": .string(stamp)])
        if try find(.records, row.id) != nil { throw LocalRuleError.conflict("这张专辑已经入库，请同步账本后核对") }
        var event: LocalRow = ["id": .string(row.id), "title": row["title"]!]
        if let draft, draft != .null {
            let taken = try takeDraft(Optional(draft).pythonText)
            if let wanted = taken["wantedItemId"]?.stringValue, !wanted.isEmpty { try linkFound(wanted, record: row.id) }
            event["draft"] = .string(taken.id)
            event["draftVia"] = taken["via"] ?? .null
        }
        try audit(modules?["acquisition"] == .bool(false) ? "添加专辑" : "记录买入", event)
        return row
    }

    private func shareAlbumNote(_ row: LocalRow) throws {
        var count = 0
        for var other in try rows(.records) where other.id != row.id && Self.sameAlbum(other, row) {
            other["noteAlbum"] = .string(row.text("noteAlbum"))
            try put(.records, other)
            count += 1
        }
        if count > 0 {
            try audit("同步专辑笔记", ["id": .string(row.id), "title": row["title"]!, "siblings": .int(count)])
        }
    }
}
