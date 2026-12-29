// 核对 web/tests/medium、lookup、release-metadata 与 record-requirements 的录入用例。
import Foundation
import ObiCore
@testable import ObiEntry
import Testing

func rawJSON(_ text: String) throws -> JSONValue { try JSONValue(data: Data(text.utf8)) }

@Test(arguments: [
    ("12\" Vinyl", Medium.vinyl), ("7″", .vinyl), ("2×LP", .vinyl), ("SACD", .cd), ("Blu-spec CD2", .cd),
    ("Cassette", .other), ("黑胶", .vinyl), ("レコード", .vinyl), ("アナログ", .vinyl), ("10inch", .vinyl),
    ("12in", .vinyl), ("12inches", .vinyl), ("12instruments", .other), ("17″", .other), ("0.7″", .other), ("", nil),
] as [(String, Medium?)])
func recognizesMedium(_ input: String, _ expected: Medium?) { #expect(mediumOf(input) == expected) }

@Test func missingAndDigitalMediaFollowTheWebLookupRules() throws {
    let lp = textFields(["format": "2×LP"])
    let empty = JSONValue.emptyObject
    #expect(recordMedium(empty) == .cd)
    #expect(recordMedium(nil) == .cd)
    #expect(recordMedium(textFields(["format": "12\" Vinyl"])) == .vinyl)
    #expect(recordMedium(try rawJSON(#"{"media":[{"position":1,"format":"LP","title":"","tracks":[]}]}"#)) == .vinyl)
    #expect(reportedMedium(lp) == .vinyl)
    #expect(reportedMedium(try rawJSON(#"{"media":[{"format":"Cassette"}]}"#)) == .other)
    for info in [empty, textFields(["format": ""]), textFields(["format": "Digital Media"]),
                 textFields(["format": "File, FLAC"]), textFields(["itunesId": "1"])] {
        #expect(reportedMedium(info) == nil)
        #expect(withLookupMedium(info, .auto) == info)
        #expect(withLookupMedium(info, .vinyl).text("format") == "Vinyl")
    }
    #expect(withLookupMedium(lp, .cd) == lp)
    #expect(mergeCatalogDetails(lp, textFields(["format": ""])).text("format") == "2×LP")
    let details = try rawJSON(#"{"format":"","media":[{"format":"CD"}],"future":{"precise":0.100000000000001}}"#)
    let merged = mergeCatalogDetails(lp, details)
    #expect(reportedMedium(merged) == .cd)
    #expect(merged["future"] == details["future"])
    #expect(mergeCatalogDetails(textFields(["barcode": "4988013047105"]),
                                textFields(["barcode": "4006381333931"])).text("barcode") == "4988013047105")
}

@Test func identityAndDigitalReferencesPreserveTheirRawEvidence() throws {
    for id in ["example-release", "discogs-1", "itunes-2", "deezer-3", "ndl-9"] {
        #expect(identityOf(identityFromId(id)) == id)
    }
    let ndl = ReleaseCandidate(try rawJSON(#"{"id":"ndl-9","releaseInfo":{"barcodeConfirmedByUser":"1","country":" uk "},"alsoIn":[{"id":"ndl-10","source":"ndl","url":""}]}"#))
    #expect(copyReleaseInfo(ndl).text("country") == "GB")
    #expect(identityFromCandidate(ndl).text("barcodeConfirmedByUser") == "1")
    #expect(candidateSources(ndl) == ["国会图书馆"])
    let mb = ReleaseCandidate(textFields(["id": "b1f0c0de-0000-4000-8000-000000000000"]))
    #expect(candidateSources(mb) == ["MusicBrainz"])
    let sources = ReleaseCandidate(try rawJSON(#"{"id":"discogs-1","alsoIn":[{"id":"itunes-2","source":"itunes"},{"id":"deezer-3","source":"deezer"}]}"#))
    #expect(candidateSources(sources) == ["Discogs", "iTunes", "Deezer"])
    let digital = ReleaseCandidate(try rawJSON(#"{"id":"itunes-2","releaseInfo":{"country":"US","format":"Digital Media","catalogNumber":"FILE","packaging":"Jewel Case","media":[{"format":"MP3","future":true}],"extension":12345678901234567890}}"#))
    let info = copyReleaseInfo(digital)
    #expect(isDigitalReference(info))
    #expect(identityOf(info) == "itunes-2")
    #expect(info.text("catalogKind") == "digital")
    #expect(info.text("country").isEmpty && info.text("format").isEmpty)
    #expect(info.text("packaging").isEmpty && info.text("catalogNumber").isEmpty)
    #expect(info["extension"] == .number("12345678901234567890"))
    #expect(info["media"]?[0]?["future"] == .bool(true))
    #expect(info["media"]?[0]?.text("format") == "")
    let evidence = try rawJSON(#"{"matrix":"X","extras":["insert"],"observations":"备注","countryOverride":"JP","country":"US"}"#)
    #expect(copyEvidence(evidence) == evidence.retaining(["matrix", "extras", "observations", "countryOverride"]))
    #expect(!isDigitalReference(try rawJSON(#"{"media":[{"format":"digital"},{"format":"CD"}]}"#)))
}

@Test func releaseTitlesAndRegionalLabels() {
    #expect(displayReleaseTitle("[Led Zeppelin IV]") == "Led Zeppelin IV")
    #expect(displayReleaseTitle("Led Zeppelin [IV]") == "Led Zeppelin [IV]")
    #expect(displayReleaseTitle("[[untitled]]") == "[[untitled]]")
    for (raw, label) in [("JP", "日版"), ("US", "外版"), ("GB", "外版"), ("", "")] {
        #expect(releaseRegion(raw) == label)
    }
    #expect(releaseRegion("", legacy: "日版") == "日版")
    for (raw, label) in [("US", "美国"), ("jp", "日本"), ("XE", "欧洲"), ("ZZ", "ZZ"), ("HK", "中国香港"),
                         ("MO", "中国澳门"), ("TW", "中国台湾"), ("XW", "全球"), ("XU", "地区待核对")] {
        #expect(regionName(raw) == label)
    }
    #expect(REGION_CHOICES.prefix(8).map(\.value) == ["JP", "US", "GB", "XE", "CN", "HK", "TW", "XW"])
    #expect(REGION_CHOICES.count == 251)
    #expect(!REGION_CHOICES.contains { $0.value == "XU" })
    #expect(regionCode(" uk ") == "GB")
    #expect(regionCode("ZZ") == "")
    for (raw, label) in [("GB", "英国"), ("jp", "日本"), ("SE", "瑞典"), ("ZZ", "地区待核对"), ("XW", "全球")] {
        #expect(displayRegion(raw, legacy: "外版") == label)
    }
    #expect(displayRegion("", legacy: "日版") == "日本（待核对）")
    #expect(displayRegion(legacy: "") == "")
    #expect(displayCopyRegion(textFields(["country": "JA"]), legacy: "外版") == "地区待核对")
    #expect(displayCopyRegion(textFields(["itunesId": "7", "country": "JP"]), legacy: "日版") == "地区待核对")
    #expect(displayCopyRegion(textFields(["country": "US", "countryOverride": "JP"])) == "日本")
    #expect(copyPressing(textFields(["country": "JP", "countryOverride": "XU"]), legacy: "日版").isEmpty)
}

@Test func recordNeedsMatchEveryServerAndWebContractCase() throws {
    let url = try #require(Bundle.module.url(forResource: "record-needs", withExtension: "json", subdirectory: "Fixtures"))
    let cases = try #require(JSONValue(data: Data(contentsOf: url)).arrayValues)
    #expect(cases.count >= 20)
    for test in cases {
        let source = try #require(test["record"])
        var draft = RecordDraft()
        draft.title = source.text("title")
        draft.artist = source.text("artist")
        draft.releaseInfo = try #require(source["releaseInfo"])
        draft.version = source.text("version")
        draft.packaging = source["packaging"]
        draft.obi = source.text("obi")
        draft.price = source.text("price")
        draft.date = source.text("date")
        draft.location = source.text("location")
        draft.status = source.text("status")
        let modules = EntryModules(acquisition: test["modules"]?["acquisition"]?.boolValue == true,
                                   circulation: test["modules"]?["circulation"]?.boolValue == true)
        let context = Comment(rawValue: test.text("name"))
        #expect(metadataNeeds(draft).map(\.label) == test["metadata"]?.arrayValues?.compactMap(\.stringValue), context)
        #expect(purchaseNeeds(draft).map(\.label) == test["purchase"]?.arrayValues?.compactMap(\.stringValue), context)
        #expect(newRecordNeeds(draft, modules: modules).map(\.label) == test["needs"]?.arrayValues?.compactMap(\.stringValue), context)
        #expect(copyObi(draft.obi, draft.releaseInfo) == test.text("wireObi"), context)
    }
}

@Test func missingFieldsHaveStableKeysAndPhysicalRegionRules() {
    var draft = RecordDraft()
    draft.releaseInfo = textFields(["manualRelease": "1", "format":"CD", "countryOverride":"JP"])
    draft.title = "示例"
    draft.artist = "艺人"
    draft.version = "标准塑料盒"
    draft.obi = "无侧标"
    draft.date = "2026-12-11"
    #expect(newRecordNeeds(draft, modules: .init(acquisition: true, circulation: false)).map(\.key) == ["price", "location"])
    #expect(copyRegion(textFields(["musicBrainzReleaseId": "x", "regionCandidates": "JP / TW"])) == "JP/TW")
    #expect(copyRegion(textFields(["musicBrainzReleaseId": "x", "country": "JP"])) == "JP")
    #expect(copyRegion(textFields(["countryOverride": "XU", "country": "JP"])).isEmpty)
}

@Test func lookupProgressUsesOnlyRelevantSources() {
    #expect(lookupSources(.barcode, medium: .cd) == [.musicbrainz, .discogs, .deezer, .itunes])
    #expect(lookupSources(.barcode, medium: .vinyl) == [.musicbrainz, .discogs])
    #expect(lookupSources(.catalog, medium: .vinyl) == [.musicbrainz, .discogs])
    #expect(lookupSources(.barcode, medium: .auto) == [.musicbrainz, .discogs, .deezer, .itunes])
    #expect(lookupSources(.catalog, medium: .auto) == [.musicbrainz, .discogs, .ndl])
}
