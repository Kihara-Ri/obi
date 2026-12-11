// 读取运输批次与逐张运费分摊的服务端结果。

/// 运输包裹。
public struct Shipment: Equatable, Sendable {
    /// 服务器原始 JSON。
    public let json: JSONValue

    /// 创建只读视图。缺失或类型错误的字段读取为 nil。
    public init(_ json: JSONValue) { self.json = json }

    /// 运输单 ID。
    public var id: String? { json["id"]?.stringValue }
    /// 运输批次号。
    public var batch: String? { json["batch"]?.stringValue }
    /// 运输方式。
    public var method: String? { json["method"]?.stringValue }
    /// 人民币运输总费。
    public var cost: Money? { json["cost"]?.moneyValue }
    /// 录入币种。
    public var currency: Currency? { json["currency"]?.currencyValue }
    /// 原币运输总费。
    public var costOriginal: Money? { json["costOriginal"]?.moneyValue }
    /// 人民币打包费。
    public var packing: Money? { json["packing"]?.moneyValue }
    /// 原币打包费。
    public var packingOriginal: Money? { json["packingOriginal"]?.moneyValue }
    /// 发出日期。
    public var date: String? { json["date"]?.stringValue }
    /// 运输备注。
    public var note: String? { json["note"]?.stringValue }
    /// 运输状态原值。
    public var status: String? { json["status"]?.stringValue }
    /// 签收日期。
    public var arrivedDate: String? { json["arrivedDate"]?.stringValue }
    /// 运输单创建时间。
    public var createdAt: String? { json["createdAt"]?.stringValue }
    /// 包裹里的副本与分摊费用。
    public var items: [ShipmentItem]? { json["items"]?.objectViews(ShipmentItem.init) }
}

/// 运输包裹中的单张副本明细。
public struct ShipmentItem: Equatable, Sendable {
    /// 服务器原始 JSON。
    public let json: JSONValue

    /// 创建只读视图。缺失或类型错误的字段读取为 nil。
    public init(_ json: JSONValue) { self.json = json }

    /// 副本 ID。
    public var recordId: String? { json["recordId"]?.stringValue }
    /// 人民币运费分摊。
    public var fee: Money? { json["fee"]?.moneyValue }
    /// 原币运费分摊。
    public var feeOriginal: Money? { json["feeOriginal"]?.moneyValue }
    /// 人民币打包费分摊。
    public var packing: Money? { json["packing"]?.moneyValue }
    /// 原币打包费分摊。
    public var packingOriginal: Money? { json["packingOriginal"]?.moneyValue }
}
