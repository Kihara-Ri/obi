// 详情可用性、曲目标题和买入展示，对照 web/src/forms/detail/{ReleasePage,ManagePage}.tsx 与 DetailDrawer.tsx。
import Foundation
import ObiCore
import ObiEntry
import ObiFlow

enum CopyDetailPresentation {
    static func allowsPhotoBatch(_ record: Record, trading: Bool) -> Bool {
        trading && (record.photoCount ?? 0) > 0 && [.domestic, .overseas].contains(record.status)
    }

    static func sourceURL(_ info: JSONValue?) -> URL? {
        guard let source = boundSource(info) else { return nil }
        let id = identityOf(info)
        let base: String
        let suffix: String
        switch source {
        case .musicbrainz:
            base = "https://musicbrainz.org/release/"
            suffix = id
        case .discogs:
            base = "https://www.discogs.com/release/"
            suffix = String(id.dropFirst("discogs-".count))
        case .deezer:
            base = "https://www.deezer.com/album/"
            suffix = String(id.dropFirst("deezer-".count))
        case .itunes:
            base = "https://music.apple.com/album/"
            suffix = String(id.dropFirst("itunes-".count))
        case .ndl:
            base = "https://ndlsearch.ndl.go.jp/books/R100000002-I"
            suffix = String(id.dropFirst("ndl-".count))
        }
        guard suffix.wholeMatch(of: /[a-zA-Z0-9-]+/) != nil else { return nil }
        return URL(string: base + suffix)
    }

    static func title(_ record: Record) -> String? {
        record.title.map(displayReleaseTitle).flatMap { $0.isEmpty ? nil : $0 }
    }

    static func initialDiscs(count: Int) -> Set<Int> { Set(0..<(count <= 2 ? max(0, count) : 1)) }

    static func tracksTitle(_ discs: [ReleaseDisc], reference: Bool) -> String {
        let count = discs.reduce(0) { $0 + $1.tracks.count }
        let title = reference ? "数字参考曲目" : "曲目"
        let discCount = discs.count > 1 && !reference ? " · \(discs.count) 碟" : ""
        return "\(title) · \(count) 首" + discCount
    }

    static func internationalPostage(record: Record, shipments: [JSONValue]) -> String? {
        guard let shipmentID = record.shipmentId, let id = record.id,
              let shipment = shipments.lazy.map(Shipment.init).first(where: { $0.id == shipmentID }),
              shipment.currency == .jpy,
              let item = shipment.items?.first(where: { $0.recordId == id }),
              let original = item.feeOriginal, let fee = item.fee else { return nil }
        return "含国际运费 \(original.formatted(as: .jpy)) ≈ \(fee.formatted(as: .cny))"
    }

    static func identityFields(_ record: Record) -> [(String, String?)] {
        [("编号", record.label),
         ("录入时间", record.createdAt?.whenFilled?.replacingOccurrences(of: "T", with: " ") ?? "未记录"),
         ("存放位置", record.storage)]
    }

    static func shipmentFields(_ shipment: Shipment, copy: String?) -> [(String, String?)] {
        let info = ShipmentPresentation(shipment)
        let item = shipment.items?.first { $0.recordId == copy }
        let fee = item?.fee?.formatted(as: .cny)
        let original = shipment.currency == .jpy ? item?.feeOriginal?.formatted(as: .jpy) : nil
        return [
            ("包裹", [info.method, info.shipped].compactMap { $0 }.joined(separator: " · ")),
            ("状态", shipment.arrivedDate?.whenFilled.map { "已签收 " + $0 } ?? "在途"),
            ("运费分摊", original.map { $0 + (fee.map { "（≈" + $0 + "）" } ?? "") } ?? fee ?? "—"),
        ]
    }

    static func purchaseFields(_ record: Record, shipments: [JSONValue]) -> [(String, String?)] {
        let currency = record.currency ?? .cny
        let postage = record.buyPostage.flatMap { $0.decimal > 0 ? $0 : nil }
        let coupon = record.coupon.flatMap { $0.decimal > 0 ? $0 : nil }
        let paid = record.price.flatMap { price in
            (postage != nil || coupon != nil)
                ? formatAmount(price.decimal + (postage?.decimal ?? 0) - (coupon?.decimal ?? 0), currency: currency)
                : nil
        }
        let rate = Money(json: record.json["rate"]).map { "100 円 = " + $0.formatted(as: .cny) }
        let fees = record.fees.flatMap { $0.decimal != 0 ? $0.formatted(as: .cny) : nil } ?? "—"
        return [
            ("金额", record.price?.formatted(as: currency) ?? "待补"),
            ("买入运费", postage?.formatted(as: currency)),
            ("优惠", coupon.map { "−" + $0.formatted(as: currency) }),
            ("实付", paid),
            ("日期", record.date?.isEmpty == false ? record.date : "待补"),
            ("渠道", record.location?.isEmpty == false ? record.location : "—"),
            ("当日汇率", currency == .jpy ? rate : nil),
            ("额外费用", [fees, internationalPostage(record: record, shipments: shipments)]
                .compactMap { $0 }.joined(separator: "\n")),
            ("折合成本", record.cost?.formatted(as: .cny) ?? "待补"),
        ]
    }
}

enum CopyEditKind: String, Identifiable {
    case metadata = "编辑专辑"
    case correction = "更正标题和版号"
    case purchase = "编辑买入信息"
    case cover = "换封面"

    var id: Self { self }
    var saveLabel: String { self == .metadata ? "保存修改" : "保存" }
    static func canSave(edited: Bool, busy: Bool) -> Bool { edited && !busy }

    static let discardPrompt = "还没有保存，确定放弃这次修改吗？"
    /// 短表单的起始高度占比，长表单直接用全高。
    var sheetHeight: CGFloat? {
        switch self {
        case .correction: 0.42
        case .purchase: 0.64
        case .metadata, .cover: nil
        }
    }
}

