// 读取发行版识别及详情字段。

/// 实物副本的发行资料。
public struct ReleaseInfo: Equatable, Sendable {
    /// 服务器原始 JSON。
    public let json: JSONValue

    /// 创建只读视图。缺失或类型错误的字段读取为 nil。
    public init(_ json: JSONValue) { self.json = json }

    /// 唱片编号。
    public var catalogNumber: String? { json["catalogNumber"]?.stringValue }
    /// 副本条码。
    public var barcode: String? { json["barcode"]?.stringValue }
    /// MusicBrainz 发行 ID。
    public var musicBrainzReleaseId: String? { json["musicBrainzReleaseId"]?.stringValue }
    /// Discogs 发行 ID。
    public var discogsReleaseId: String? { json["discogsReleaseId"]?.stringValue }
    /// Deezer ID。
    public var deezerId: String? { json["deezerId"]?.stringValue }
    /// iTunes ID。
    public var itunesId: String? { json["itunesId"]?.stringValue }
    /// 国立国会图书馆书目 ID。
    public var ndlBibId: String? { json["ndlBibId"]?.stringValue }
    /// 用户确认条码的标记。
    public var barcodeConfirmedByUser: String? { json["barcodeConfirmedByUser"]?.stringValue }
    /// 手动录入标记。
    public var manualRelease: String? { json["manualRelease"]?.stringValue }
    /// 非正式发行标记。
    public var unofficial: String? { json["unofficial"]?.stringValue }
    /// 厂牌。
    public var label: String? { json["label"]?.stringValue }
    /// 发行国家或地区。
    public var country: String? { json["country"]?.stringValue }
    /// 用户更正的发行地区。
    public var countryOverride: String? { json["countryOverride"]?.stringValue }
    /// 目录资料类型。
    public var catalogKind: String? { json["catalogKind"]?.stringValue }
    /// 待核对发行版标记。
    public var pendingRelease: String? { json["pendingRelease"]?.stringValue }
    /// 资料来源登记的条码。
    public var barcodes: [String]? { json["barcodes"]?.stringArray }
    /// 发行日期。
    public var releaseDate: String? { json["releaseDate"]?.stringValue }
    /// 版本说明。
    public var edition: String? { json["edition"]?.stringValue }
    /// 发行版包装。
    public var packaging: String? { json["packaging"]?.stringValue }
    /// 介质格式。
    public var format: String? { json["format"]?.stringValue }
    /// 碟数原文。
    public var discCount: String? { json["discCount"]?.stringValue }
    /// 内圈刻码。
    public var matrix: String? { json["matrix"]?.stringValue }
    /// 附属物说明。
    public var extras: String? { json["extras"]?.stringValue }
    /// 版本观察备注。
    public var observations: String? { json["observations"]?.stringValue }
    /// 曲目原文。
    public var tracklist: [String]? { json["tracklist"]?.stringArray }
    /// 介质及分碟曲目资料。
    public var media: [JSONValue]? { json["media"]?.objectViews { $0 } }
    /// 同版候选发行地区。
    public var regionCandidates: String? { json["regionCandidates"]?.stringValue }
    /// 其余候选发行 ID。
    public var alternateReleaseIds: String? { json["alternateReleaseIds"]?.stringValue }
}

private extension JSONValue {
    var stringArray: [String]? {
        guard let arrayValues else { return nil }
        let values = arrayValues.compactMap(\.stringValue)
        return values.count == arrayValues.count ? values : nil
    }
}
