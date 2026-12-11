// 检查查询界面的按钮状态、提示与结果顺序，对照 web/src/pages/{LookupPage,LookupCard,AlbumResults}.tsx。
import Foundation
@testable import Obi
import ObiCatalog
import ObiCore
import ObiEntry
import Testing

@Test func lookupCandidateActionAndMediumStates() throws {
    let physical = ReleaseCandidate(try lookupPresentationJSON(#"{"id":"discogs-42","releaseInfo":{"format":"CD","barcodeConfirmedByUser":"1"}}"#))
    let digital = ReleaseCandidate(try lookupPresentationJSON(#"{"id":"itunes-42","releaseInfo":{"format":"Digital Media"}}"#))
    #expect(LookupPresentation.candidateAction(physical, confirming: false, busy: false) == "以此入库")
    #expect(LookupPresentation.candidateAction(physical, confirming: true, busy: false) == "确认为这张的版本")
    #expect(LookupPresentation.candidateAction(digital, confirming: true, busy: false) == "使用作品资料")
    #expect(LookupPresentation.candidateAction(physical, confirming: false, busy: true) == "读取中…")
    #expect(!LookupPresentation.actionAllowed(busy: false, locked: false, asksMedium: true, chosen: nil))
    #expect(LookupPresentation.actionAllowed(busy: false, locked: false, asksMedium: true, chosen: .cd))
    #expect(!LookupPresentation.actionAllowed(busy: false, locked: true, asksMedium: false, chosen: .vinyl))
    #expect(!LookupPresentation.actionAllowed(busy: true, locked: false, asksMedium: false, chosen: nil))
    #expect(LookupPresentation.exactTitle([physical]) == "本地已确认 1 个版本")
    #expect(LookupPresentation.exactTitle([]) == "资料库没有精确匹配")
    #expect(LookupPresentation.copyConfirmation(question: true) == "已复制，连同提问")
    #expect(LookupPresentation.targetTitle("[Title]") == "正在为「Title」确认发行版")
    #expect(LookupPresentation.moreVersions(3) == "还有 3 个版本")
}

@Test func lookupSortingPreservesSourceOrderInsideOwnedGroups() throws {
    let owned = Record(try lookupPresentationJSON(#"{"title":"Wish You Were Here","artist":"Pink Floyd","releaseInfo":{"catalogNumber":"TOCP-0002"}}"#))
    let albums = try JSONDecoder().decode([CatalogAlbum].self, from: Data("""
        [{"id":"a","title":"Animals","artist":"Pink Floyd","year":"","kind":"album","source":"musicbrainz","cover":""},
         {"id":"b","title":"Wish You Were Here","artist":"Pink Floyd","year":"","kind":"album","source":"musicbrainz","cover":""},
         {"id":"c","title":"Meddle","artist":"Pink Floyd","year":"","kind":"album","source":"musicbrainz","cover":""}]
        """.utf8))
    #expect(LookupPresentation.rankAlbums(albums, records: [owned]).map(\.id) == ["b", "a", "c"])
    let variants = try [
        #"{"id":"a","releaseInfo":{"catalogNumber":"TOCP 1"}}"#,
        #"{"id":"b","releaseInfo":{"catalogNumber":"TOCP-2 / ＴＯＣＰ−０００２"}}"#,
        #"{"id":"c","releaseInfo":{"catalogNumber":"TOCP 3"}}"#,
    ].map { ReleaseCandidate(try lookupPresentationJSON($0)) }
    #expect(LookupPresentation.rankVersions(variants, owned: [owned]).map(\.id) == ["b", "a", "c"])
    #expect(LookupGenres.labels(["ROCK", "rock", "示例风格", "jazz"]) == ["摇滚", "示例风格", "爵士"])
}

private func lookupPresentationJSON(_ content: String) throws -> JSONValue {
    try JSONValue(data: Data(content.utf8))
}
