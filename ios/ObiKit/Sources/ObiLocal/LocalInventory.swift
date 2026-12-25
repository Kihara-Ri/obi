// 库存移动、上架与回收站。对照 storage.py 的 bulk、save_listing_details。
import Foundation
import ObiCore

enum ListingRules {
    static func clean(_ data: LocalRow) throws -> LocalRow {
        let channel = data.text("channel").stripped, url = data.text("url").stripped
        try ensure(channel.pyLength <= 100 && url.pyLength <= 2000, "上架资料过长")
        if !url.isEmpty {
            let parts = URLComponents(string: url)
            try ensure(["http", "https"].contains(parts?.scheme?.lowercased() ?? "") && parts?.host?.isEmpty == false
                       && parts?.user == nil && parts?.password == nil, "请填写 http 或 https 商品链接")
        }
        return ["listingChannel": .string(channel), "listingUrl": .string(url)]
    }

    /// 从手动录入的闲鱼链接取商品编号。
    static func itemID(_ row: LocalRow) -> String? {
        let channel = row.text("listingChannel").stripped.lowercased()
        guard channel.isEmpty || ["闲鱼", "xianyu", "goofish"].contains(channel),
              let url = URLComponents(string: row.text("listingUrl")), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              ["goofish.com", "www.goofish.com", "h5.m.goofish.com"].contains(url.host?.lowercased() ?? ""), url.port == nil,
              url.path == "/item" || url.path == "/item/" else { return nil }
        let ids = url.queryItems?.filter { $0.name == "id" }.compactMap(\.value) ?? []
        return ids.count == 1 && ids[0].matches("[0-9]{1,32}") ? ids[0] : nil
    }
}

extension LocalStore {
    private func markListed(_ row: inout LocalRow, _ listing: LocalRow?) throws {
        try ensure(["overseas", "domestic"].contains(row.status), "只有库存中的专辑能标记上架")
        row["listed"] = .bool(true)
        if let listing { row.merge(listing) }
    }

    func bulk(_ body: LocalRow) throws -> JSONValue {
        let ids = body.uniqueIDs("ids"), action = body.text("action")
        try ensure(!ids.isEmpty, "请先选择专辑")
        if ["list", "unlist"].contains(action) { try requireModule("trading") }
        if action.hasSuffix("to_overseas") || action.hasSuffix("to_domestic") { try requireModule("circulation") }
        var listing: LocalRow?
        if let raw = body["listing"], raw != .null {
            guard action == "list", let data = LocalRow(raw) else { throw LocalRuleError.invalid("上架资料格式不正确") }
            listing = try ListingRules.clean(data)
        }
        for id in ids {
            var row = try get(.records, .string(id))
            let old = row
            try change(&row, action: action, listing: listing)
            row.bump()
            try put(.records, row)
            try audit(action, ["id": .string(id), "before": old.json])
        }
        return LocalRow(dictionaryLiteral: ("count", .int(ids.count))).json
    }

    private func change(_ row: inout LocalRow, action: String, listing: LocalRow?) throws {
        let stocked = ["overseas", "domestic"].contains(row.status)
        func previous(_ name: String, _ status: String) throws -> LocalRow {
            guard let before = try lastAudit(name, row.id), row.status == status, row.revision == before.revision + 1 else {
                throw LocalRuleError.invalid("这张专辑之后又有变动，无法撤销；请手动处理")
            }
            return before
        }
        switch action {
        case "to_overseas":
            try ensure(row.status == "domestic", "只有国内库存的专辑能调回海外")
            row["status"] = .string("overseas")
            row.remove("shipmentId", "listed", "label")
        case "undo_to_overseas":
            let before = try previous("to_overseas", "overseas")
            row["status"] = .string("domestic")
            if before["shipmentId"].truthy { row["shipmentId"] = before["shipmentId"] }
            if before["label"].truthy, let batch = try get(.shipments, row["shipmentId"])["batch"]?.stringValue {
                row["label"] = .string(batch + "-" + (before.text("label").components(separatedBy: "-").last ?? ""))
            }
            if before["listed"].truthy { row["listed"] = before["listed"] }
        case "to_domestic":
            try ensure(row.status == "overseas", "只有海外库存的专辑能手动标为国内库存")
            row["status"] = .string("domestic")
        case "undo_to_domestic":
            _ = try previous("to_domestic", "domestic")
            row["status"] = .string("overseas")
        case "list":
            try checkNotReserved(row.id)
            try markListed(&row, listing)
        case "unlist":
            try ensure(stocked, "只有库存中的专辑能取消上架")
            row.remove("listed")
        case "delete":
            try ensure(stocked, "在途或已售的专辑不能移除；请先处理包裹或交易")
            row["previousStatus"] = row["status"]
            row["status"] = .string("trash")
        case "restore":
            try ensure(row.status == "trash", "只能恢复回收站记录")
            row["status"] = row["previousStatus"] ?? .string("domestic")
        default: throw LocalRuleError.invalid("不支持的操作")
        }
    }

    func saveListing(_ body: LocalRow) throws -> JSONValue {
        let mode = body.text("mode")
        try ensure(body.keys == ["mode", "entries"] && ["list", "edit"].contains(mode), "上架资料格式不正确")
        let entries = body[rows: "entries"]
        try ensure(!entries.isEmpty, "请先选择专辑")
        try ensure(entries.allSatisfy { entry in
            entry.keys == ["id", "revision", "channel", "url"] && !entry.id.isEmpty && entry.revision >= 0
                && entry["revision"]?.intValue != nil && ["channel", "url"].allSatisfy { entry[$0]?.stringValue != nil }
        }, "上架资料格式不正确")
        try ensure(Set(entries.map(\.id)).count == entries.count, "上架副本重复")
        let listings = try entries.map(ListingRules.clean)
        try requireModule("trading")
        for (entry, listing) in zip(entries, listings) {
            var row = try get(.records, entry["id"])
            guard row.revision == entry.revision, row["listed"].truthy == (mode == "edit") else {
                throw LocalRuleError.conflict("专辑的上架状态或资料已变更，请重新打开表单")
            }
            let before = row
            if mode == "list" { try checkNotReserved(row.id) }
            try markListed(&row, listing)
            if mode == "edit", listing.members.allSatisfy({ before.text($0.key) == $0.value.stringValue }) { continue }
            if let item = ListingRules.itemID(row), mode == "list" || ListingRules.itemID(before) != item,
               try rows(.records).contains(where: { $0.id != row.id && ListingRules.itemID($0) == item }) {
                throw LocalRuleError.conflict("该闲鱼商品已关联其他副本，请核对上架资料")
            }
            row.bump()
            try put(.records, row)
            try audit(mode == "edit" ? "修改上架信息" : "list", ["id": .string(row.id), "before": before.json])
        }
        return LocalRow(dictionaryLiteral: ("count", .int(entries.count))).json
    }
}

extension LocalRow {
    /// 去重后的编号清单，保持顺序。
    func uniqueIDs(_ key: String) -> [String] {
        var seen = Set<String>()
        return self[key]?.arrayValues?.compactMap(\.stringValue).filter { seen.insert($0).inserted } ?? []
    }
}
