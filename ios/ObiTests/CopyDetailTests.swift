// 详情展示与入口条件，对照 web/src/forms/DetailDrawer.tsx、detail/ManagePage.tsx 和 Tracklist.tsx。
import Foundation
import ObiCore
import Testing
@testable import Obi

private func copyJSON(_ text: String) throws -> JSONValue { try JSONValue(data: Data(text.utf8)) }

@Test func detailActionsFollowModuleAndStockConditions() throws {
    #expect(CopyEditKind.correction.sheetHeight != nil && CopyEditKind.purchase.sheetHeight != nil)
    #expect(CopyEditKind.metadata.sheetHeight == nil && CopyEditKind.cover.sheetHeight == nil)
    #expect(CopyEditKind.canSave(edited: true, busy: false))
    #expect(!CopyEditKind.canSave(edited: false, busy: false))
    #expect(!CopyEditKind.canSave(edited: true, busy: true))
    #expect(CopyEditKind.discardPrompt == "还没有保存，确定放弃这次修改吗？")
    for status in ["domestic", "overseas", "sold", "shipping", "trash", "transit"] {
        let record = Record(try copyJSON("""
        {"status":"\(status)","photoCount":1}
        """))
        #expect(!CopyDetailPresentation.allowsPhotoBatch(record, trading: false))
        #expect(CopyDetailPresentation.allowsPhotoBatch(record, trading: true) == ["domestic", "overseas"].contains(status))
    }
    #expect(!CopyDetailPresentation.allowsPhotoBatch(Record(try copyJSON(#"{"status":"domestic","photoCount":0}"#)), trading: true))
}

@Test func detailSourceLinksAndTrackDisclosureDefaults() throws {
    let link = CopyDetailPresentation.sourceURL(try copyJSON(#"{"discogsReleaseId":"12345"}"#))
    #expect(link?.absoluteString == "https://www.discogs.com/release/12345")
    #expect(CopyDetailPresentation.sourceURL(try copyJSON(#"{"discogsReleaseId":"//test"}"#)) == nil)
    #expect(CopyDetailPresentation.initialDiscs(count: 0).isEmpty)
    #expect(CopyDetailPresentation.initialDiscs(count: 2) == [0, 1])
    #expect(CopyDetailPresentation.initialDiscs(count: 3) == [0])
    let tracks = ReleaseInfo(try copyJSON(#"{"tracklist":["1-01 A","2-01 B"]}"#)).trackDiscs
    #expect(CopyDetailPresentation.tracksTitle(tracks, reference: false) == "曲目 · 2 首 · 2 碟")
    #expect(CopyDetailPresentation.tracksTitle(tracks, reference: true) == "数字参考曲目 · 2 首")
}

@Test func internationalPostageUsesBothServerAmountsAndKeepsMissingCost() throws {
    let record = Record(try copyJSON(#"{"id":"copy","shipmentId":"shipment","price":"","cost":null}"#))
    let shipment = try copyJSON(#"{"id":"shipment","currency":"JPY","items":[{"recordId":"copy","feeOriginal":"155","fee":"7.31"}]}"#)
    let text = CopyDetailPresentation.internationalPostage(record: record, shipments: [shipment])
    #expect(text == "含国际运费 155 円 ≈ ¥7.31")
    #expect(CopyDetailPresentation.internationalPostage(record: record, shipments: []) == nil)
    let rows = CopyDetailPresentation.purchaseFields(record, shipments: [shipment])
    #expect(rows.first { $0.0 == "折合成本" }?.1 == "待补")
}

@Test func managePageRowsMatchWeb() throws {
    let record = Record(try copyJSON(#"{"id":"copy","createdAt":"2026-07-05T09:30:00","price":"400","currency":"JPY","rate":"5","buyPostage":"100","coupon":"50","label":"","storage":"A-1"}"#))
    let identity = CopyDetailPresentation.identityFields(record)
    #expect(identity.first { $0.0 == "录入时间" }?.1 == "2026-07-05 09:30:00")
    #expect(identity.first { $0.0 == "存放位置" }?.1 == "A-1")
    #expect(ShelfPayment(record).converted == "≈ ¥22.5")
    #expect(ShelfPayment(Record(try copyJSON(#"{"currency":"JPY","rate":"5","price":""}"#))).converted == nil)

    let shipped = Shipment(try copyJSON(#"{"method":"EMS","date":"2026-08-01","currency":"JPY","items":[{"recordId":"copy","feeOriginal":"155","fee":"7.31"}]}"#))
    let rows = CopyDetailPresentation.shipmentFields(shipped, copy: "copy")
    #expect(rows.map(\.1) == ["EMS · 2026-08-01 发货", "在途", "155 円（≈¥7.31）"])
    let arrived = Shipment(try copyJSON(#"{"method":"EMS","date":"2026-08-01","currency":"CNY","arrivedDate":"2026-08-09","items":[{"recordId":"copy","fee":"7.31"}]}"#))
    #expect(CopyDetailPresentation.shipmentFields(arrived, copy: "copy").map(\.1) == ["EMS · 2026-08-01 发货", "已签收 2026-08-09", "¥7.31"])
    #expect(CopyDetailPresentation.shipmentFields(arrived, copy: "other").last?.1 == "—")
}

@Test func favoriteStateUsesAlbumGroupingAndReadsWaitingBody() throws {
    let cached = try #require(CopyFavoriteState(try copyJSON(#"{"favorites":{"a":true,"b":true},"recordAlbumIds":{"a":"x","b":"x","c":"y"}}"#)))
    #expect(cached.includes("a", copy: "b"))
    #expect(!cached.includes("a", copy: "c"))
    let body = Data(#"{"recordId":"b","liked":false}"#.utf8)
    #expect(CopyFavoriteState.intent(path: "/api/album-favorites", body: body)?.liked == false)
    #expect(CopyFavoriteState.intent(path: "/api/records", body: body) == nil)
}
