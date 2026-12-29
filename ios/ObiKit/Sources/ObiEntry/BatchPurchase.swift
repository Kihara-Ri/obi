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

    public func items(_ rows: [JSONValue]) throws -> [JSONValue] {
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

    public func body(_ rows: [JSONValue]) throws -> Data {
        let body = try JSONValue.object([.init("items", .array(items(rows)))]).sortedKeys.encoded()
        guard body.count <= 50 * 1024 * 1024 else { throw RecordEntryError.bodyTooLarge }
        return body
    }
}
