// 固定网页查询类型、最近记录和账本匹配，对照 web/src/core/lookup.ts。
import Foundation
import ObiCatalog
import ObiCore
import Testing

func lookupJSON(_ string: String) throws -> JSONValue { try JSONValue(data: Data(string.utf8)) }

@Test func lookupClassifiesLikeWeb() throws {
    #expect(try LookupQuery(" ４９８８‐０００ ００００２１ ") == .barcode("4988000000021"))
    #expect(try LookupQuery("  ＳＲＣＬ−１２３４  ") == .catalog("ＳＲＣＬ−１２３４"))
    #expect(try LookupQuery("F-STOP") == .catalog("F-STOP"))
    #expect(try LookupQuery("123") == .catalog("123"))
    #expect(try LookupQuery("U2") == .catalog("U2"))
    #expect(try LookupQuery("Studio 54 Vol 1") == .text("Studio 54 Vol 1"))
    #expect(try LookupQuery("Pink Floyd") == .text("Pink Floyd"))
    #expect(try LookupQuery("关淑怡 2024") == .text("关淑怡 2024"))
    #expect(throws: LookupInputError.empty) { try LookupQuery(" \n") }
    #expect(throws: LookupInputError.length) { try LookupQuery("2") }
    #expect(throws: LookupInputError.characters) { try LookupQuery("--") }
    #expect(throws: LookupInputError.barcode("条码校验位不对，请核对是否输错了一位")) {
        try LookupQuery("4988000000029")
    }
}

@Test func recentQueriesLimitAndDeduplicateByStoredText() {
    let rows = (0..<10).map(String.init)
    #expect(LookupRecent.adding("2", to: rows) == ["2", "0", "1", "3", "4", "5", "6", "7"])
    #expect(LookupRecent.adding("floyd", to: ["Floyd", "floyd"]) == ["floyd", "Floyd"])
    #expect(LookupRecent.decode(LookupRecent.encode(rows)) == Array(rows.prefix(8)))
    #expect(LookupRecent.decode(Data(#"["A",null,4,"B"]"#.utf8)) == ["A", "B"])
    #expect(LookupRecent.decode(Data("broken".utf8)).isEmpty)
}

@Test func lookupMatchesExactLocalEvidenceAcrossStatuses() throws {
    let sold = Record(try lookupJSON(#"{"id":"sold","status":"sold","title":"The A.B.","artist":"The Band","releaseInfo":{"barcode":" 0-1234 ","catalogNumber":"AB-0001 / ＴＯＣＰ−０００２"}}"#))
    let trash = Record(try lookupJSON(#"{"id":"trash","status":"trash","title":"The AB","artist":"","releaseInfo":{"barcode":"01234","catalogNumber":"TOCP0002"}}"#))
    let other = Record(try lookupJSON(#"{"id":"other","title":"The AB","artist":"Other","releaseInfo":{"barcode":"1234","catalogNumber":"AB-00010"}}"#))
    let records = [sold, other, trash]
    #expect(LookupOwnership.matching(records, query: .barcode("01234")) == [sold, trash])
    #expect(LookupOwnership.matching(records, query: .catalog("ab 0001")) == [sold])
    #expect(LookupOwnership.matching(records, query: .catalog("tocp-0002")) == [sold, trash])
    #expect(LookupOwnership.albums(records, title: "The AB", artist: "Band") == [sold, trash])
    #expect(LookupOwnership.note([sold, trash], circulation: false) == "已有 2 张（已售出、回收站）")
}

@Test func pendingReviewsSortAndUseDigitalOrManualStatus() throws {
    let records = try [
        #"{"id":"first","status":"overseas","title":"[Album]","artist":"Artist","releaseInfo":{"barcode":"0-1234-5678"}}"#,
        #"{"id":"sold","status":"sold","releaseInfo":{"pendingRelease":"1"}}"#,
        #"{"id":"digital","status":"domestic","releaseInfo":{"itunesId":"42"}}"#,
        #"{"id":"handled","status":"domestic","releaseInfo":{"itunesId":"42","manualRelease":"1"}}"#,
        #"{"id":"trash","status":"trash"}"#,
        #"{"id":"physical","status":"transit","releaseInfo":{"musicBrainzReleaseId":"record","format":"CD"}}"#,
        #"{"id":"shipping","status":"shipping","releaseInfo":{"pendingRelease":"1","manualRelease":"1"}}"#,
    ].map { Record(try lookupJSON($0)) }
    #expect(LookupOwnership.pending(records).compactMap(\.id) == ["digital", "first", "shipping"])
    let search = VerificationSearch(record: records[0])
    #expect(search.input == "012345678")
    #expect(search.fallback == "Album Artist")
    #expect(LookupOwnership.status(.overseas, circulation: false) == "收藏中")
}
