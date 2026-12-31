// 实物副本的字段校验与必填项。对照 domain_record.py 与 server/inventory/record_requirements.py。
import Foundation
import ObiCore
import ObiEntry

enum RecordRules {
    static let metadataFields = ["title", "artist", "cover", "coverSource", "version", "packaging",
                                 "pressing", "obi", "note", "noteAlbum", "storage", "releaseInfo", "vinyl"]
    private static let texts = ["location", "note", "noteAlbum", "tradeNote", "version", "pressing", "obi",
                                "condition", "tag", "storage", "releaseYear", "rawRemark"]
    static let coverPattern = #"/api/cover/[0-9a-f]{16}\.(jpg|png|webp)"#

    static func clean(_ data: LocalRow) throws -> LocalRow {
        var row = data
        row.remove("rateQuote", "label")
        if row.has("stockLot") {
            let lot = UUID(uuidString: row.text("stockLot"))
            try ensure(lot != nil, "同款库存标识无效")
            row["stockLot"] = .string(lot!.uuidString.lowercased())
        }
        for (key, name) in [("title", "专辑名"), ("artist", "艺人")] {
            let text = row.text(key).stripped
            try ensure(!text.isEmpty, "请填写\(name)")
            try ensure(text.pyLength <= 500, "名称过长")
            row[key] = .string(text)
        }
        try cleanPurchase(&row)
        // 售出状态、上架标记与派生字段只由各自的操作写入。
        row.remove("rate", "rateSource", "listed", "listingChannel", "listingUrl", "listingOrder", "xianyuItemId",
                   "listingDescription", "listingDraft", "listingPreparation", "editionEvidence", "manufacturedIn", "salesCopy")
        for key in texts {
            let text = row.text(key).stripped
            try ensure(text.pyLength <= 50000, "备注过长")
            row[key] = .string(text)
        }
        let cover = row.text("cover")
        try ensure(cover.isEmpty || cover.matches(coverPattern), "封面数据不正确")
        row["cover"] = .string(cover)
        if let info = row["releaseInfo"] { row["releaseInfo"] = try ReleaseRules.clean(info).json }
        if let raw = row["vinyl"] {
            let vinyl = try PackagingRules.cleanVinyl(raw)
            try ensure(vinyl == nil || [nil, .vinyl].contains(knownMedium(row["releaseInfo"])),
                       "只有黑胶副本可以填写黑胶规格与品相")
            row["vinyl"] = vinyl?.json
        }
        if let raw = row["packaging"] {
            let packaging = try PackagingRules.clean(raw)
            row["packaging"] = packaging.members.isEmpty ? nil : packaging.json
        }
        return row
    }

    private static func cleanPurchase(_ row: inout LocalRow) throws {
        row["date"] = .string(try LocalDay.clean(row["date"], "买入日期", optional: true))
        let currency = row["currency"] ?? .string("JPY")
        row["currency"] = currency == .string("RMB") ? .string("CNY") : currency
        try ensure(["CNY", "JPY"].contains(row["currency"]?.stringValue ?? ""), "买入币种应为日元或人民币")
        let price = try LocalMoney.optional(row["price"], "买入金额")
        row["price"] = price.map(LocalMoney.json) ?? .string("")
        var paid = [String: Decimal]()
        for (key, name) in [("buyPostage", "买入运费"), ("coupon", "优惠")] {
            paid[key] = row[key].truthy ? try LocalMoney.optional(row[key], name) ?? 0 : 0
            row[key] = LocalMoney.json(paid[key]!)
        }
        if let price {
            let total = [price, paid["buyPostage"]!].map(LocalMoney.cents).reduce(0, +)
            try ensure(LocalMoney.cents(paid["coupon"]!) <= total, "优惠不能超过买入金额加买入运费")
        } else {
            try ensure(paid.values.allSatisfy { LocalMoney.cents($0) == 0 }, "填写了买入运费或优惠，请同时填写买入金额")
        }
        row["fees"] = LocalMoney.json(try LocalMoney.optional(row["fees"], "额外买入费用") ?? 0)
        let actual = try LocalMoney.optional(row["actual"], "实际人民币支出")
        row["actual"] = row.text("currency") == "CNY" ? .string("") : actual.map(LocalMoney.json) ?? .string("")
        if let ask = row["askPrice"] {
            row["askPrice"] = try LocalMoney.optional(ask, "对外售价").map(LocalMoney.json)
        }
    }

    static func knownMedium(_ info: JSONValue?) -> Medium? {
        let discs = info?["media"]?.arrayValues?.map { $0["format"]?.stringValue } ?? []
        return ([info?["format"]?.stringValue] + discs).lazy.compactMap { mediumOf($0) }.first
    }

    /// 按这次写入的种类检查必填项，previous 为 nil 表示新增。
    static func checkNeeds(_ item: LocalRow, previous: LocalRow?, acquisition: Bool, metadataOnly: Bool) throws {
        var needs: [String] = []
        let purchase = ["price", "date", "location", "currency", "fees", "buyPostage", "coupon"]
        if let previous {
            var merged = previous
            merged.merge(item)
            if metadataOnly { needs = metadataNeeds(merged) }
            else if acquisition, purchase.contains(where: item.has) { needs = purchaseNeeds(merged) }
        } else {
            needs = metadataNeeds(item) + (acquisition ? purchaseNeeds(item) : [])
        }
        try ensure(needs.isEmpty, "还差：" + needs.joined(separator: "、"))
    }

    private static func metadataNeeds(_ row: LocalRow) -> [String] {
        let info = LocalRow(row["releaseInfo"])?.json ?? .object([])
        let region = copyRegion(info)
        let obi = ["带侧标", "无侧标", "原无侧标"].contains(row.text("obi"))
            || !region.isEmpty && !region.split(separator: "/").contains("JP")
        return [releaseSettled(info) ? nil : "发行版", reportedMedium(info) == nil ? "介质" : nil,
                row.text("title").stripped.isEmpty ? "专辑名" : nil, row.text("artist").stripped.isEmpty ? "艺人" : nil,
                region.isEmpty ? "地区" : nil, packagingKnown(row) ? nil : "包装", obi ? nil : "侧标"].compactMap { $0 }
    }

    private static func packagingKnown(_ row: LocalRow) -> Bool {
        if row["packaging"]?["structure"]?.stringValue == "unknown" { return false }
        let version = row.text("version").stripped
        if version == "待核对" { return false }
        let catalog = (row["releaseInfo"]?["packaging"]?.stringValue ?? "").stripped
        return [version, catalog].contains { !["", "unknown", "[unknown]", "待核对", "不清楚"].contains($0.lowercased()) }
    }

    private static func purchaseNeeds(_ row: LocalRow) -> [String] {
        [("price", "买入金额"), ("date", "买入日期"), ("location", "购买渠道")].compactMap { key, name in
            let value = row[key]
            return value == nil || value == .null || value.pythonText.stripped.isEmpty ? name : nil
        }
    }
}
