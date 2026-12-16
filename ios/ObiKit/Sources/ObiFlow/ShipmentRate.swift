// 日元表单报价及提示行，对照 web/src/core/{use-rate,rates}.ts、web/src/forms/shipShared.tsx 和 server/routes.py。
import Foundation
import ObiCore
import ObiNetwork
import Observation

/// 发货日的服务端汇率报价，单位为每 100 日元兑换的人民币。
public struct ShipmentRateQuote: Equatable, Sendable {
    /// 请求日期。
    public let requestedDate: String
    /// 实际报价日期，可能早于请求日期。
    public let quoteDate: String?
    /// 服务端发布的汇率。
    public let rate: Money?
    /// 服务端状态，例如 exact、previous、future、unavailable。
    public let status: String
    /// 是否为临时报价。
    public let provisional: Bool

    /// 读取 /api/rate 或包裹内已入账的 rateQuote。
    public init?(_ json: JSONValue) {
        guard let requested = (json["requestedDate"] ?? json["date"])?.stringValue,
              let status = json["status"]?.stringValue else { return nil }
        requestedDate = requested
        quoteDate = json["quoteDate"]?.stringValue
        rate = Money(json: json["rate"])
        self.status = status
        provisional = json["provisional"]?.boolValue == true
    }

    /// 网页报价提示，保留实际报价日和未来状态。
    public var text: String {
        if status == "future" { return "未来汇率未知" }
        guard let rate else { return "暂无可靠汇率" }
        let prefix = quoteDate.flatMap { $0 != requestedDate || provisional ? "\($0) 报价 · " : nil } ?? ""
        return prefix + "100 円 = " + shipmentYuan(rate.decimal)
    }
}

/// 只查发货日汇率的服务。缺网络或无可用响应时返回 nil。
public struct ShipmentRateService: Sendable {
    private let fetch: @Sendable (String) async -> ShipmentRateQuote?

    /// 使用已授权的网络客户端发出 GET /api/rate。
    public init(client: APIClient) {
        fetch = { date in
            guard let response = try? await client.get("/api/rate", query: [.init(name: "date", value: date)]),
                  let json = try? JSONValue(data: response.body) else { return nil }
            return ShipmentRateQuote(json)
        }
    }

    /// 注入相同契约的报价来源。
    public init(fetch: @escaping @Sendable (String) async -> ShipmentRateQuote?) {
        self.fetch = fetch
    }

    /// 返回同日的报价，离线时跳过请求。
    public func quote(for date: String, online: Bool) async -> ShipmentRateQuote? {
        guard online, !Task.isCancelled, (try? FlowDay.validate(date, name: "发货日期")) != nil else { return nil }
        let result = await fetch(date)
        guard !Task.isCancelled, result?.requestedDate == date else { return nil }
        return result
    }
}

@MainActor @Observable
final class ShipmentRatePreview {
    private(set) var quote: ShipmentRateQuote?
    private(set) var loading = false
    private var request = UUID()

    func clear() {
        request = UUID()
        quote = nil
        loading = false
    }

    func reload(date: String?, online: Bool, service: ShipmentRateService) async {
        guard !Task.isCancelled else { return }
        clear()
        guard let date, online else { return }
        let request = self.request
        loading = true
        let result = await service.quote(for: date, online: online)
        guard request == self.request else { return }
        loading = false
        if !Task.isCancelled { quote = result }
    }
}

extension ShipmentDraft {
    // 仅用于在线草稿的折合成本一行，公式来自 shipShared.shipCny。
    @MainActor func rateLine(_ preview: ShipmentRatePreview, online: Bool) -> String? {
        guard currency == .jpy || needsJPYRate, online else { return nil }
        let quote = preview.quote
        if quote?.status == "future" { return "先记日元，发货日汇率公布后自动折算" }
        func convert(_ text: String, _ unit: Currency) -> Decimal? {
            guard let amount = Self.amount(text) else { return nil }
            if unit == .cny || amount == 0 { return amount }
            return quote?.rate.map { Self.rounded(amount * $0.decimal / 100, scale: 2) }
        }
        let converted = convert(cost, currency).flatMap { a in
            convert(packingWire, packingCurrency).flatMap { b in convert(duty, dutyCurrency).map { a + b + $0 } }
        }
        let amount = cost.isEmpty ? "—" : converted.map(shipmentYuan) ?? "待定"
        let showQuote = quote?.rate != nil || !cost.isEmpty && converted == nil
        let source = quote?.text ?? (preview.loading ? "查询汇率…" : "暂无可靠汇率")
        return "折合成本 " + amount + (showQuote ? " · " + source : "")
    }
}

func shipmentYuan(_ value: Decimal) -> String {
    let format = Decimal.FormatStyle(locale: Locale(identifier: "en_US_POSIX"))
        .precision(.fractionLength(2)).grouping(.never).rounded(rule: .toNearestOrAwayFromZero)
    return "¥" + value.formatted(format)
}
