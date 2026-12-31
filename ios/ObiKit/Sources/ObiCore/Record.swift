// 读取副本与发行资料的浏览和录入字段，保留完整服务器行。

/// 实物副本在服务器上的状态，上架标记由 Record.listed 独立表示。
public enum RecordStatus: Equatable, Sendable {
    /// 海外库存。
    case overseas
    /// 海外运往国内途中。
    case transit
    /// 国内库存。
    case domestic
    /// 已记录售出，待买家确认收货。
    case shipping
    /// 已售出。
    case sold
    /// 回收站。
    case trash
    /// 尚未识别的服务器状态。
    case other(String)

    /// 读取服务器状态值。
    public init(_ value: String) {
        switch value {
        case "overseas": self = .overseas
        case "transit": self = .transit
        case "domestic": self = .domestic
        case "shipping": self = .shipping
        case "sold": self = .sold
        case "trash": self = .trash
        default: self = .other(value)
        }
    }
}

/// 一张实物副本。
public struct Record: Equatable, Sendable {
    /// 服务器原始 JSON。
    public let json: JSONValue

    /// 创建只读视图。缺失或类型错误的字段读取为 nil。
    public init(_ json: JSONValue) { self.json = json }

    /// 副本 ID。
    public var id: String? { json["id"]?.stringValue }
    /// 专辑名称。
    public var title: String? { json["title"]?.stringValue }
    /// 艺人。
    public var artist: String? { json["artist"]?.stringValue }
    /// 账本状态。
    public var status: RecordStatus? { json["status"]?.stringValue.map(RecordStatus.init) }
    /// 买入日期。
    public var date: String? { json["date"]?.stringValue }
    /// 买入币种。
    public var currency: Currency? { json["currency"]?.currencyValue }
    /// 原币买入金额。
    public var price: Money? { json["price"]?.moneyValue }
    /// 原币买入运费。
    public var buyPostage: Money? { json["buyPostage"]?.moneyValue }
    /// 原币优惠金额。
    public var coupon: Money? { json["coupon"]?.moneyValue }
    /// 人民币附加费用。
    public var fees: Money? { json["fees"]?.moneyValue }
    /// 实际支付的人民币金额。
    public var actual: Money? { json["actual"]?.moneyValue }
    /// 服务器派生的人民币成本。
    public var cost: Money? { json["cost"]?.moneyValue }
    /// 运费等日元费用待折算时，服务器另给的不含运费买入成本；不参与利润和合计。
    public var buyCost: Money? { json["buyCost"]?.moneyValue }
    /// 单张专辑上的成本文字。
    public var costLabel: String {
        if let cost { return "成本 " + cost.formatted(as: .cny) }
        if let buyCost { return "成本 " + buyCost.formatted(as: .cny) + " · 运费待折算" }
        return "成本待补"
    }
    /// 封面引用。
    public var cover: String? { json["cover"]?.stringValue }
    /// 购买渠道。
    public var location: String? { json["location"]?.stringValue }
    /// 实物存放位置。
    public var storage: String? { json["storage"]?.stringValue }
    /// 版本说明。
    public var version: String? { json["version"]?.stringValue }
    /// 实物版次。
    public var pressing: String? { json["pressing"]?.stringValue }
    /// 侧标状态。
    public var obi: String? { json["obi"]?.stringValue }
    /// 实物包装资料。
    public var packaging: JSONValue? { json["packaging"]?.objectValue }
    /// 黑胶规格与品相。
    public var vinyl: JSONValue? { json["vinyl"]?.objectValue }
    /// 副本备注。
    public var note: String? { json["note"]?.stringValue }
    /// 专辑备注。
    public var noteAlbum: String? { json["noteAlbum"]?.stringValue }
    /// 实物照片张数。
    public var photoCount: Int? { json["photoCount"]?.intValue }
    /// 照片修订号。
    public var photoRevision: Int? { json["photoRevision"]?.intValue }
    /// 副本修订号。
    public var revision: Int? { json["revision"]?.intValue }
    /// 入库时间。
    public var createdAt: String? { json["createdAt"]?.stringValue }
    /// 运输单 ID。
    public var shipmentId: String? { json["shipmentId"]?.stringValue }
    /// 副本运输编号。
    public var label: String? { json["label"]?.stringValue }
    /// 销售单 ID。
    public var saleId: String? { json["saleId"]?.stringValue }
    /// 是否已上架。
    public var listed: Bool? { json["listed"]?.boolValue }
    /// 手动设置的对外售价。
    public var askPrice: Money? { json["askPrice"]?.moneyValue }
    /// 上架顺序。
    public var listingOrder: Int? { json["listingOrder"]?.intValue }
    /// 发行资料。
    public var releaseInfo: ReleaseInfo? { json["releaseInfo"]?.objectValue.map(ReleaseInfo.init) }
}
