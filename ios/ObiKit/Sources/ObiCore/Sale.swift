// 读取销售单与逐张分摊的服务端结果。

/// 销售单。
public struct Sale: Equatable, Sendable {
    /// 服务器原始 JSON。
    public let json: JSONValue

    /// 创建只读视图。缺失或类型错误的字段读取为 nil。
    public init(_ json: JSONValue) { self.json = json }

    /// 销售单 ID。
    public var id: String? { json["id"]?.stringValue }
    /// 售出日期。
    public var date: String? { json["date"]?.stringValue }
    /// 销售状态原值。
    public var status: String? { json["status"]?.stringValue }
    /// 确认收货日期。
    public var receivedDate: String? { json["receivedDate"]?.stringValue }
    /// 退款日期。
    public var refundDate: String? { json["refundDate"]?.stringValue }
    /// 是否未发货即退款。
    public var unshipped: Bool? { json["unshipped"]?.boolValue }
    /// 人民币成交总价。
    public var gross: Money? { json["gross"]?.moneyValue }
    /// 人民币平台总费用。
    public var fees: Money? { json["fees"]?.moneyValue }
    /// 人民币寄出总运费。
    public var postage: Money? { json["postage"]?.moneyValue }
    /// 人民币打包费。
    public var packing: Money? { json["packing"]?.moneyValue }
    /// 人民币退回运费。
    public var returnPostage: Money? { json["returnPostage"]?.moneyValue }
    /// 录入币种。
    public var currency: Currency? { json["currency"]?.currencyValue }
    /// 原币成交总价。
    public var grossOriginal: Money? { json["grossOriginal"]?.moneyValue }
    /// 原币平台总费用。
    public var feesOriginal: Money? { json["feesOriginal"]?.moneyValue }
    /// 原币寄出总运费。
    public var postageOriginal: Money? { json["postageOriginal"]?.moneyValue }
    /// 原币打包费。
    public var packingOriginal: Money? { json["packingOriginal"]?.moneyValue }
    /// 收货地址。
    public var address: String? { json["address"]?.stringValue }
    /// 交易备注。
    public var note: String? { json["note"]?.stringValue }
    /// 交易渠道。
    public var channel: String? { json["channel"]?.stringValue }
    /// 平台订单 ID。
    public var orderId: String? { json["orderId"]?.stringValue }
    /// 销售单创建时间。
    public var createdAt: String? { json["createdAt"]?.stringValue }
    /// 逐张成交与分摊明细。
    public var items: [SaleItem]? { json["items"]?.objectViews(SaleItem.init) }
}

/// 销售单中的单张副本明细。
public struct SaleItem: Equatable, Sendable {
    /// 服务器原始 JSON。
    public let json: JSONValue

    /// 创建只读视图。缺失或类型错误的字段读取为 nil。
    public init(_ json: JSONValue) { self.json = json }

    /// 副本 ID。
    public var recordId: String? { json["recordId"]?.stringValue }
    /// 人民币成交价。
    public var gross: Money? { json["gross"]?.moneyValue }
    /// 人民币平台费用分摊。
    public var fees: Money? { json["fees"]?.moneyValue }
    /// 人民币寄出运费分摊。
    public var postage: Money? { json["postage"]?.moneyValue }
    /// 人民币打包费分摊。
    public var packing: Money? { json["packing"]?.moneyValue }
    /// 人民币退款金额。
    public var refund: Money? { json["refund"]?.moneyValue }
    /// 人民币到手金额。
    public var net: Money? { json["net"]?.moneyValue }
    /// 服务器派生的人民币利润。
    public var profit: Money? { json["profit"]?.moneyValue }
    /// 人民币退回运费分摊。
    public var returnPostage: Money? { json["returnPostage"]?.moneyValue }
    /// 原币成交价。
    public var grossOriginal: Money? { json["grossOriginal"]?.moneyValue }
    /// 原币平台费用分摊。
    public var feesOriginal: Money? { json["feesOriginal"]?.moneyValue }
    /// 原币寄出运费分摊。
    public var postageOriginal: Money? { json["postageOriginal"]?.moneyValue }
    /// 原币打包费分摊。
    public var packingOriginal: Money? { json["packingOriginal"]?.moneyValue }
}
