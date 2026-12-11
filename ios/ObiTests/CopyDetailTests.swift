// 详情展示与入口条件，对照 web/src/forms/DetailDrawer.tsx、detail/ManagePage.tsx 和 Tracklist.tsx。
import Foundation
import ObiCore
import Testing
@testable import Obi

private func copyJSON(_ text: String) throws -> JSONValue { try JSONValue(data: Data(text.utf8)) }

@Test func detailActionsFollowModuleAndStockConditions() throws {
    #expect(CopyEditKind.menu(acquisition: false) == [.correction, .cover])
    #expect(CopyEditKind.menu(acquisition: true) == [.correction, .purchase, .cover])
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

@Test func favoriteStateUsesAlbumGroupingAndReadsWaitingBody() throws {
    let cached = try #require(CopyFavoriteState(try copyJSON(#"{"favorites":{"a":true,"b":true},"recordAlbumIds":{"a":"x","b":"x","c":"y"}}"#)))
    #expect(cached.includes("a", copy: "b"))
    #expect(!cached.includes("a", copy: "c"))
    let body = Data(#"{"recordId":"b","liked":false}"#.utf8)
    #expect(CopyFavoriteState.intent(path: "/api/album-favorites", body: body)?.liked == false)
    #expect(CopyFavoriteState.intent(path: "/api/records", body: body) == nil)
}
