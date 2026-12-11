// 核对网页复制原文和生产记录路由的精确正文，对照 web/src/core/lookup-text.ts 与 pages/confirmRelease.ts。
import Foundation
import ObiCatalog
import ObiCore
import ObiEntry
import Testing

@Test func copyReleaseAndQuestionMatchWebText() throws {
    let candidate = ReleaseCandidate(try lookupJSON(#"{"id":"discogs-42","artist":"Pink Floyd","title":"Wish You Were Here","url":"https://www.discogs.com/release/42","releaseInfo":{"discogsReleaseId":"42"}}"#))
    let info = try lookupJSON("""
        {
          "country":"JP","barcode":"012345678905","catalogNumber":"TOCP-0002","releaseDate":"2026-01-02",
          "format":"CD","label":"示例厂牌","edition":"再版","packaging":"Jewel Case","discCount":"2",
          "matrix":"不复制","extras":"不复制","observations":"不复制",
          "media":[
            {"position":1,"format":"CD","title":"不在文字中","tracks":[{"number":"A1","position":1,"title":" Shine On ","lengthMs":59500}]},
            {"position":2,"format":"CD","tracks":[{"position":3,"title":"Wish You Were Here"}]}
          ]
        }
        """)
    let expected = """
        Pink Floyd - Wish You Were Here
        唱片编号：TOCP-0002
        条码：012345678905
        厂牌：示例厂牌
        发行地区：JP
        本版发行日期：2026-01-02
        包装：Jewel Case
        版次 / 版本说明：再版
        介质：CD
        碟数：2
        资料来源：Discogs https://www.discogs.com/release/42
        我的收藏：已有 1 张（收藏中）

        CD 1
        A1. Shine On (1:00)

        CD 2
        3. Wish You Were Here
        """
    #expect(LookupCopyText.release(candidate, info: info, owned: "已有 1 张（收藏中）") == expected)
    #expect(LookupCopyText.question(expected, info: info) == """
        下面是我查到的一份 CD 发行版资料。请介绍这张专辑和这个具体版本（收录内容、与其他版次的区别、值不值得收），不确定或资料里没有的地方请直接说明，不要编造。

        \(expected)
        """)
    let legacy = try lookupJSON(#"{"tracklist":["1-02 Twenty-One"," Encore "],"discCount":1,"format":"Digital Media"}"#)
    #expect(LookupCopyText.release(candidate, info: legacy).hasSuffix("\n\n曲目\n2. Twenty-One\n2. Encore"))
    #expect(LookupCopyText.question("资料", info: legacy).hasPrefix("下面是我查到的一份发行版资料。"))
    let vinyl = try lookupJSON(#"{"format":"12-inch Vinyl"}"#)
    #expect(LookupCopyText.question("资料", info: vinyl).hasPrefix("下面是我查到的一份黑胶发行版资料。"))
}

@Test func verificationEncodesProductionRequests() throws {
    let cases = try #require(loadVerificationFixture()["cases"]?.arrayValues)
    #expect(cases.count == 4)
    for entry in cases {
        let name = try #require(entry["name"]?.stringValue)
        let before = Record(try #require(entry["before"]))
        let after = Record(try #require(entry["after"]))
        let medium = try #require(entry["medium"]?.stringValue.flatMap(LookupMedium.init(rawValue:)))
        let change: RecordChange
        if name == "mark-handled" {
            change = try ReleaseVerification.markHandled(before)
        } else {
            let candidate = ReleaseCandidate(try #require(entry["candidate"]))
            change = try ReleaseVerification.bind(candidate, details: candidate.releaseInfo, to: before, medium: medium)
        }
        #expect(change.path == entry["path"]?.stringValue)
        #expect(String(decoding: change.body, as: UTF8.self) == entry["bodyUTF8"]?.stringValue, Comment(rawValue: name))
        #expect(ReleaseVerification.target(path: change.path, body: change.body) == before.id)
        #expect(LookupOwnership.needsVerification(after) == (name == "digital-reference"))
        #expect(after.releaseInfo?.barcode == before.releaseInfo?.barcode)
        #expect(after.releaseInfo?.matrix == before.releaseInfo?.matrix)
    }
}

@Test func verificationRequiresPhysicalMediumAndRevision() throws {
    let reference = ReleaseCandidate(try lookupJSON(#"{"id":"itunes-42","releaseInfo":{"format":"Digital Media"}}"#))
    let record = Record(try lookupJSON(#"{"id":"record","revision":2}"#))
    #expect(throws: VerificationError.self) {
        try ReleaseVerification.bind(reference, details: reference.releaseInfo, to: record, medium: .auto)
    }
    #expect(throws: RecordChangeError.missingRevision) {
        try ReleaseVerification.markHandled(Record(try lookupJSON(#"{"id":"record"}"#)))
    }
}

@MainActor @Test func lookupPrefillKeepsSelectedReleaseAndRequiresPhysicalReview() async throws {
    let catalog = CatalogService(clientProvider: { nil })
    let modules = EntryModules(acquisition: false, circulation: false)
    let cases = try #require(loadVerificationFixture()["cases"]?.arrayValues)
    let physical = try #require(cases.first { $0["name"]?.stringValue == "bind-physical" })
    let selected = ReleaseCandidate(try #require(physical["candidate"]))
    let entry = RecordEntryModel(catalog: catalog, modules: modules, isOffline: { true })

    await entry.prefillCatalogRelease(selected, details: selected.releaseInfo, medium: .auto)

    #expect(entry.phase == .bound)
    #expect(entry.draft.title == "Wish You Were Here")
    #expect(entry.draft.artist == "Pink Floyd")
    #expect(identityOf(entry.draft.releaseInfo) == "discogs-42")
    #expect(ReleaseInfo(entry.draft.releaseInfo).tracklist == ["1-01 Shine On"])
    #expect(entry.needs.contains(.packaging))
    #expect(!entry.needs.contains(.price))
    #expect(!entry.canSave)

    let digital = try #require(cases.first { $0["name"]?.stringValue == "digital-reference" })
    let reference = ReleaseCandidate(try #require(digital["candidate"]))
    let referenceEntry = RecordEntryModel(catalog: catalog, modules: modules, isOffline: { true })
    await referenceEntry.prefillCatalogRelease(reference, details: reference.releaseInfo, medium: .auto)
    #expect(referenceEntry.entryKind == .pending)
    #expect(referenceEntry.lockPending)
    #expect(referenceEntry.needs.contains(.medium))
}


private func loadVerificationFixture() throws -> JSONValue {
    let file = try #require(Bundle.module.url(forResource: "release-verification", withExtension: "json",
                                                subdirectory: "Fixtures"))
    return try JSONValue(data: Data(contentsOf: file))
}
