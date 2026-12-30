// 批量采购的等额分摊；与 web/src/core/batch-purchases.ts 保持一致。
import Foundation
import ObiCore

public struct BatchPurchase: Equatable, Sendable {
    public var currency: Currency = .jpy
    public var date = ""
    public var location = ""
    public var status = "overseas"
    public var order = ""
    public var postage = "0"
    public var coupon = "0"
    public var fees = "0"
    public init() {}

    /// 保存成功后记住渠道和币种，下一次录入（单张或批量）直接带出。
    public func remember(in defaults: UserDefaults = .standard) {
        defaults.set(location.trimmingCharacters(in: .whitespacesAndNewlines), forKey: EntryPreferences.location)
        defaults.set(currency.rawValue, forKey: EntryPreferences.currency)
    }

    public enum Invalid: LocalizedError {
        case amount, count, information, duplicate, currency, negative
        public var errorDescription: String? {
            switch self {
            case .amount: "请输入有效金额（日元为整数）"
            case .count: "请选择 1–500 张唱片"
            case .information: "请填写整单购买日期和渠道"
            case .duplicate: "同一张草稿不能重复入账"
            case .currency: "请核对每张唱片的单价与币种"
            case .negative: "某张优惠超过单价加运费，请调整整单优惠"
            }
        }
    }

    public static func minor(_ raw: String, _ currency: Currency) throws -> Int64 {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = value.isEmpty ? "0" : value
        guard t.range(of: #"^[0-9]+(?:\.[0-9]{1,2})?$"#, options: .regularExpression) != nil,
              let amount = Decimal(string: t, locale: Locale(identifier: "en_US_POSIX")) else { throw Invalid.amount }
        let scaled = amount * (currency == .jpy ? 1 : 100)
        guard scaled <= 1_000_000_000_000 else { throw Invalid.amount }
        let n = NSDecimalNumber(decimal: scaled).int64Value
        guard Decimal(n) == scaled else { throw Invalid.amount }
        return n
    }

    public static func money(_ amount: Int64, _ currency: Currency) -> String {
        currency == .jpy ? String(amount) : String(amount / 100) + "." + String(format: "%02lld", amount % 100)
    }

    public static func allocate(_ raw: String, count: Int, currency: Currency) throws -> [Int64] {
        guard 1...500 ~= count else { throw Invalid.count }
        let n = try minor(raw, currency)
        let c = Int64(count)
        return (0..<count).map { n / c + (Int64($0) < n % c ? 1 : 0) }
    }

    public static func quantity(_ row: JSONValue) -> Int { row["_quantity"]?.intValue ?? 1 }
    public static func count(_ rows: [JSONValue]) -> Int { rows.reduce(0) { $0 + quantity($1) } }
    public static func draftIDs(_ row: JSONValue) -> [String] {
        ([row.text("purchaseDraft")] + (row["_siblings"]?.arrayValues ?? []).map { $0.text("id") }).filter { !$0.isEmpty }
    }
    static func expand(_ rows: [JSONValue]) throws -> [JSONValue] {
        guard 1...500 ~= count(rows) else { throw Invalid.count }
        return try rows.flatMap { row -> [JSONValue] in
            let quantity = Self.quantity(row)
            let siblings = row["_siblings"]?.arrayValues ?? []
            guard 1...500 ~= quantity, row.text("purchaseDraft").isEmpty || quantity == 1 + siblings.count else { throw Invalid.count }
            let base = JSONValue.object((row.objectMembers ?? []).filter { !["_quantity","_siblings","_lot"].contains($0.key) })
            guard quantity > 1 else { return [base] }
            let lot = row.text("_lot")
            guard UUID(uuidString: lot) != nil else { throw Invalid.count }
            let shared = base.withText("stockLot", lot.lowercased())
            return (0..<quantity).map { index in
                guard index > 0 else { return shared }
                let cleared = JSONValue.object((shared.objectMembers ?? []).filter { $0.key != "purchaseDraft" })
                    .with("photos", .array([])).with("packaging", remapPackagingPhotos(shared["packaging"], entries: []) ?? .null)
                guard siblings.indices.contains(index-1) else { return cleared }
                let sibling = siblings[index-1]
                return cleared.withText("purchaseDraft", sibling.text("id")).withText("note", sibling.text("note"))
            }
        }
    }

    public func items(_ input: [JSONValue]) throws -> [JSONValue] {
        let rows = try Self.expand(input)
        guard !date.isEmpty, !location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Invalid.information }
        let ids = rows.map { $0.text("purchaseDraft") }.filter { !$0.isEmpty }
        guard Set(ids).count == ids.count else { throw Invalid.duplicate }
        let posts = try Self.allocate(postage, count: rows.count, currency: currency)
        let discounts = try Self.allocate(coupon, count: rows.count, currency: currency)
        let extra = try Self.allocate(fees, count: rows.count, currency: .cny)
        return try rows.enumerated().map { index, row in
            let price = row.text("price")
            guard row.text("currency") == currency.rawValue, !price.isEmpty else { throw Invalid.currency }
            let post = try Self.minor(row.text("buyPostage"), currency) + posts[index]
            let discount = try Self.minor(row.text("coupon"), currency) + discounts[index]
            let fee = try Self.minor(row.text("fees"), .cny) + extra[index]
            guard try Self.minor(price, currency) + post >= discount else { throw Invalid.negative }
            let note = [row.text("note"), order.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "订单号：" + order.trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty }.joined(separator: "\n")
            return row.overlay(textFields(["currency": currency.rawValue, "date": date, "location": location.trimmingCharacters(in: .whitespacesAndNewlines),
                "status": status, "note": note, "actual": "", "price": price,
                "buyPostage": Self.money(post, currency), "coupon": Self.money(discount, currency), "fees": Self.money(fee, .cny)]))
        }
    }

    public func paidTotal(_ items:[JSONValue]) throws -> String {
        let sum = try items.reduce(Int64(0)) { s,r in
            try s+Self.minor(r.text("price"),currency)+Self.minor(r.text("buyPostage"),currency)-Self.minor(r.text("coupon"),currency)
        }
        return Self.money(sum,currency)
    }
    public func body(_ rows: [JSONValue]) throws -> Data {
        let body = try JSONValue.object([.init("items", .array(items(rows)))]).sortedKeys.encoded()
        guard body.count <= 50 * 1024 * 1024 else { throw RecordEntryError.bodyTooLarge }
        return body
    }
}
