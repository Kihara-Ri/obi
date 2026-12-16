// 功能依赖、展示运动和导出调价契约。
import Foundation
import ObiCore
import Testing
@testable import Obi

@Test func featureDependenciesPreserveGalleryHome() throws {
    var choice = FeatureChoice(LedgerSnapshot())
    choice.enabled = .init(1)
    choice.startPage = "gallery"
    choice.enabled.toggle(2)
    #expect(choice.enabled.bits == 11)
    choice.enabled.toggle(8)
    #expect(choice.enabled.bits == 1)
    choice.enabled.toggle(1)
    let body = try JSONValue(data: JSONEncoder().encode(choice))
    #expect(body["startPage"]?.stringValue == "gallery")
    #expect(body["enabled"]?["showcase"]?.boolValue == false)
}

@Test func galleryPolarityAndSpeed() {
    var options = GalleryOptions()
    #expect(GalleryMode.allCases.count == 9)
    for mode in GalleryMode.allCases {
        options.mode = mode
        options.pace = 2
        #expect(options.interval == mode.seconds)
        options.pace = 4
        #expect(options.interval == mode.seconds / 2)
    }
    #expect(OrbitPose(.ring, 1).yaw == -32)
    #expect(OrbitPose(.ring, -1).yaw == 32)
    #expect(OrbitPose(.flow, 0).x == 0)
}

@Test func priceEditsOnlyWriteChangedPriceWithOriginalRevision() throws {
    let row = try testRecord(#"{"id":"a","revision":4,"askPrice":"60"}"#)
    func payload(_ value: String, revision: Int = 4) throws -> Data? {
        try PriceDraft.changes([row], ["a": .init(revision: revision, value: value)])
    }
    #expect(try payload("60") == nil)
    #expect(throws: PriceDraft.Failure.self) { try payload("70", revision: 3) }
    #expect(throws: PriceDraft.Failure.self) { try payload("-1") }
    for value in ["70", ""] {
        let data = try #require(try payload(value))
        let object = try JSONValue(data: data)
        let item = try #require(object["items"]?.arrayValues?.first)
        #expect(item["id"]?.stringValue == "a")
        #expect(item["revision"]?.intValue == 4)
        #expect(item["askPrice"]?.stringValue == value)
        #expect(item["cost"] == nil)
    }
}

@Test func backupInspectionRejectsUnrelatedFiles() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    for bad in ["[]", "title,price", "PK\u{3}\u{4}", #"{"format":"other","records":[],"sales":[]}"#] {
        try Data(bad.utf8).write(to: file)
        #expect(throws: (any Error).self) { try BackupPreview(source: file) }
    }
    try Data(#"{"format":"album-ledger","records":[],"sales":[]}"#.utf8).write(to: file)
    let preview = try BackupPreview(source: file)
    #expect(!preview.archive)
    #expect(preview.summary.contains("0 张专辑"))
    #expect(preview.file != file)
}

@Test func roamingPreservesPartialTravelAndStopsSmoothly() {
    var ramp = CruiseSpeed()
    #expect(ramp.advance(8, seconds: 0.25) == 7)
    #expect(ramp.advance(8, seconds: 0.25) == 8)
    #expect(ramp.advance(0, seconds: 0.175) == 1)
    #expect(ramp.advance(0, seconds: 0.175) == 0)
    #expect(CruiseSpeed.wrap(27.375, period: 27) == 0.375)
    #expect(CruiseSpeed.wrap(-0.5, period: 27) == 26.5)
}

@Test func unverifiedBackHidesCatalogAndDigitalTracks() throws {
    for fragment in [#""pendingRelease":"1","manualRelease":"1""#, #""catalogKind":"digital""#, #""format":"CD""#] {
        let row = try testRecord(#"{"releaseInfo":{\#(fragment),"catalogNumber":"X","barcode":"123","tracklist":["test"]}}"#)
        let back = AlbumBackFacts(row)
        #expect(back.pending)
        #expect(back.tracks.isEmpty && back.catalog.isEmpty && back.barcode.isEmpty)
    }
}

@Test func vinylSidesRequireOriginalSideLetters() throws {
    let row = try testRecord(#"{"releaseInfo":{"manualRelease":"1","format":"Vinyl","catalogNumber":"ABC / DEF","media":[{"format":"Vinyl","tracks":[{"number":"A1","title":"one","lengthMs":60000},{"number":"B1","title":"two","lengthMs":31000}]}]}}"#)
    let back = AlbumBackFacts(row)
    #expect(back.sides.map(\.label) == ["A", "B"])
    #expect(back.catalog == "ABC")
    #expect(back.summary.contains("1:31"))
    let noSides = try testRecord(#"{"releaseInfo":{"manualRelease":"1","format":"Vinyl","tracklist":["one","two"]}}"#)
    #expect(AlbumBackFacts(noSides).sides.isEmpty)
}
