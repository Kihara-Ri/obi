// 查询售出日的日元报价，对照 web/src/core/{rates,use-rate}.ts 与 server/routes.py 的 api_rate。
import Foundation
import ObiCore
import ObiNetwork

/// 日元兑人民币的服务端报价，每一百日元对应 rate 元。
public struct TradeRateQuote: Equatable, Sendable {
    /// 申请报价的账本日期。
    public let requestedDate: String
    /// 实际发布的报价日期，未查得时为 nil。
    public let quoteDate: String?
    /// 每一百日元对应的人民币金额。
    public let rate: Money?
    /// 服务端报价来源。
    public let source: String?
    /// 服务端状态，如 exact、previous、pending 或 future。
    public let status: String?
    /// 正式报价尚未发布时的临时报价标记。
    public let provisional: Bool

    /// 从服务器返回的报价对象读取字段。
    public init?(_ json: JSONValue?) {
        guard let requested = json?["requestedDate"]?.stringValue else { return nil }
        requestedDate = requested
        quoteDate = json?["quoteDate"]?.stringValue
        rate = Money(json: json?["rate"])
        source = json?["source"]?.stringValue
        status = json?["status"]?.stringValue
        provisional = json?["provisional"]?.boolValue ?? false
    }

    /// 与网页一致，使用实际报价日期说明临时或前日汇率。
    public var label: String {
        if status == "future" { return "未来汇率未知" }
        guard let rate else { return "暂无可靠汇率" }
        let prefix = quoteDate.flatMap { $0 != requestedDate || provisional ? "\(LedgerDate.day($0))报价 · " : nil } ?? ""
        return prefix + "100 円 = " + rate.formatted(as: .cny)
    }
}

/// 复用 ObiNetwork 授权会话的日元报价客户端。
public struct TradeRateClient: Sendable {
    private let client: APIClient

    /// 绑定当前已授权的 API 客户端。
    public init(client: APIClient) { self.client = client }

    /// 断网、请求失败、取消或日期不匹配时返回 nil，报价不影响保存入队。
    public func quote(for date: String, isOnline: Bool) async -> TradeRateQuote? {
        guard isOnline, TradeRules.dateValue(date) != nil, !Task.isCancelled else { return nil }
        guard let response = try? await client.get("/api/rate", query: [.init(name: "date", value: date)]),
              !Task.isCancelled, let json = try? JSONValue(data: response.body),
              let quote = TradeRateQuote(json), quote.requestedDate == date else { return nil }
        return quote
    }
}
