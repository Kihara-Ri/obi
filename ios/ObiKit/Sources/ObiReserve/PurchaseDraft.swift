// Agent 买入草稿及原币报价，对照 web/src/core/purchase-drafts.ts 和 web/src/pages/PurchaseDrafts.tsx。
import Foundation
import ObiCore

public struct PurchaseDraft: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let artist: String
    public let currency: Currency?
    public let price: Money?
    public let buyPostage: Money?
    public let date: String?
    public let location: String?
    public let url: URL?
    public let catalogNumber: String?
    public let barcode: String?
    public let condition: String?
    public let note: String?
    public let via: String?
    public let wantedItemID: String?
    public let wantedFor: String?
    public let createdAt: String

    public init?(_ raw: JSONValue) {
        guard let id = raw["id"]?.stringValue, !id.isEmpty else { return nil }
        self.id = id
        title = raw.text("title")
        artist = raw.text("artist")
        currency = raw["currency"]?.stringValue.flatMap(Currency.init)
        price = Money(json: raw["price"])
        buyPostage = Money(json: raw["buyPostage"])
        date = raw["date"]?.stringValue
        location = raw["location"]?.stringValue
        let link = raw["url"]?.stringValue.flatMap { URL(string: $0) }
        url = ["http", "https"].contains(link?.scheme?.lowercased() ?? "") && link?.host != nil ? link : nil
        catalogNumber = raw["catalogNumber"]?.stringValue
        barcode = raw["barcode"]?.stringValue
        condition = raw["condition"]?.stringValue
        note = raw["note"]?.stringValue
        via = raw["via"]?.stringValue
        wantedItemID = raw["wantedItemId"]?.stringValue
        wantedFor = raw["wantedFor"]?.stringValue
        createdAt = raw.text("createdAt")
    }

    public static func read(_ snapshot: LedgerSnapshot) -> [Self] {
        snapshot.settings["purchase-drafts-v1"]?["drafts"]?.arrayValues?.compactMap(Self.init) ?? []
    }

    public var quote: String? { formatted(price) }

    public var details: String {
        let amounts = [quote, formatted(buyPostage).map { "运费 " + $0 }]
            .compactMap { $0 }.joined(separator: " + ")
        return [wantedFor.map { "为\($0)找的" }, amounts, location, date.map { "买入日期 " + LedgerDate.day($0) },
                catalogNumber.map { "唱片编号 " + $0 }, barcode.map { "条码 " + $0 }, condition, via]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func formatted(_ amount: Money?) -> String? {
        guard let amount, let currency else { return nil }
        if currency == .cny { return amount.formatted(as: currency) }
        let format = Decimal.FormatStyle(locale: Locale(identifier: "zh_CN"))
            .precision(.fractionLength(0)).rounded(rule: .toNearestOrAwayFromZero)
        return "JP¥" + amount.decimal.formatted(format)
    }

    public var entryNote: String {
        [condition.map { "品相：\($0)" }, note, url?.absoluteString].compactMap { $0 }
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
