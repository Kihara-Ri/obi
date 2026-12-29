// 详情可用性、曲目标题和买入展示，对照 web/src/forms/detail/{ReleasePage,ManagePage}.tsx 与 DetailDrawer.tsx。
import Foundation
import ObiCore
import ObiEntry
import ObiFlow

enum CopyDetailPresentation {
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

    /// 编号后面的小字：什么时候录入、放在哪里。
    static func identityNote(_ record: Record) -> String {
        let created = record.createdAt?.whenFilled.map { LedgerDate.moment($0) + " 录入" } ?? "录入时间未记录"
        return [created, record.storage?.whenFilled.map { "存放 " + $0 }].compactMap { $0 }.joined(separator: " · ")
    }

    static func shipmentFields(_ shipment: Shipment, copy: String?) -> [(String, String?)] {
        let info = ShipmentPresentation(shipment)
        let item = shipment.items?.first { $0.recordId == copy }
        let fee = item?.fee?.formatted(as: .cny)
        let original = shipment.currency == .jpy ? item?.feeOriginal?.formatted(as: .jpy) : nil
        let arrived = shipment.arrivedDate?.whenFilled.map { "→ " + LedgerDate.day($0) + "签收" }
        return [
            (info.method, [info.shipped, arrived ?? "· 在途"].compactMap { $0 }.joined(separator: " ")),
            ("运费分摊", original.map { $0 + (fee.map { "（≈" + $0 + "）" } ?? "") } ?? fee ?? "—"),
        ]
    }

    static func purchaseCost(_ record: Record) -> String { record.cost?.formatted(as: .cny) ?? "待补" }

    private static func purchaseExtras(_ record: Record) -> (postage: Money?, coupon: Money?) {
        (record.buyPostage.flatMap { $0.decimal > 0 ? $0 : nil }, record.coupon.flatMap { $0.decimal > 0 ? $0 : nil })
    }

    /// 首行是实付，没有运费和优惠时就是金额。没有额外费用不列第二行。
    static func purchaseFields(_ record: Record, shipments: [JSONValue]) -> [(String, String?)] {
        let currency = record.currency ?? .cny
        let (postage, coupon) = purchaseExtras(record)
        let paid = record.price.flatMap { price in
            (postage != nil || coupon != nil)
                ? formatAmount(price.decimal + (postage?.decimal ?? 0) - (coupon?.decimal ?? 0), currency: currency)
                : nil
        }
        let fees = record.fees.flatMap { $0.decimal != 0 ? $0.formatted(as: .cny) : nil }
        let freight = internationalPostage(record: record, shipments: shipments)
        return [
            (paid == nil ? "金额" : "实付", paid ?? record.price?.formatted(as: currency) ?? "待补"),
            ("额外费用", fees ?? freight.map { _ in "—" }),
        ]
    }

    /// 实付和额外费用下面的小字：各由哪几项组成。
    static func purchaseDetails(_ record: Record, shipments: [JSONValue]) -> [String: String] {
        let currency = record.currency ?? .cny
        let (postage, coupon) = purchaseExtras(record)
        var details: [String: String] = [:]
        if let price = record.price, postage != nil || coupon != nil {
            details["实付"] = ["金额 " + price.formatted(as: currency), postage.map { "+ 运费 " + $0.formatted(as: currency) },
                             coupon.map { "− 优惠 " + $0.formatted(as: currency) }].compactMap { $0 }.joined(separator: " ")
        }
        details["额外费用"] = internationalPostage(record: record, shipments: shipments)
        return details
    }

    /// 买入卡片末行的图标短句。
    static func purchaseFacts(_ record: Record) -> [PurchaseFact] {
        let rate = record.currency == .jpy ? Money(json: record.json["rate"]).map { "100 円 = " + $0.formatted(as: .cny) } : nil
        return [
            PurchaseFact(kind: .date, text: record.date?.whenFilled.map { LedgerDate.day($0) } ?? "日期待补"),
            record.location?.whenFilled.map { PurchaseFact(kind: .shop, text: $0) },
            rate.map { PurchaseFact(kind: .rate, text: $0) },
        ].compactMap { $0 }
    }
}

struct PurchaseFact: Identifiable, Equatable {
    enum Kind: String { case date = "买入日期", shop = "购买渠道", rate = "当日汇率" }
    let kind: Kind
    let text: String
    var id: Kind { kind }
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
        case .purchase: 0.86
        case .metadata, .cover: nil
        }
    }
}

