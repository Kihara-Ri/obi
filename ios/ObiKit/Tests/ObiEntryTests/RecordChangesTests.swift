// 验证 web/src/forms/{record/buildPayload,RecordCorrectionForm,PurchaseForm} 的副本编辑正文。
import Foundation
import ObiCore
import Testing
@testable import ObiEntry

private func detailCase(_ name: String) throws -> (record: Record, path: String, body: String) {
    let url = try #require(Bundle.module.url(forResource: "copy-detail", withExtension: "json", subdirectory: "Fixtures"))
    let fixture = try JSONValue(data: Data(contentsOf: url))
    let item = try #require(fixture["cases"]?.arrayValues?.first { $0["name"]?.stringValue == name })
    return (Record(try #require(item["before"])), try #require(item["path"]?.stringValue),
            try #require(item["bodyUTF8"]?.stringValue))
}

private func check(_ change: RecordChange, _ expected: (record: Record, path: String, body: String)) {
    #expect(change.path == expected.path)
    #expect(change.body == Data(expected.body.utf8))
}

@Test @MainActor func metadataOnlySendsChangedFieldsAndLeavesExistingPhotosAlone() throws {
    let expected = try detailCase("metadata")
    let images = RecordEntryModel.existingPhotos(expected.record)
    var draft = RecordDraft(record: expected.record)
    #expect(!RecordChanges.metadataDirty(record: expected.record, draft: draft, photos: images))
    draft.note = "示例副本备注"
    draft.noteAlbum = "示例共享备注"
    check(try RecordChanges.metadata(record: expected.record, draft: draft, photos: images), expected)
    draft.note = expected.record.note ?? ""
    draft.noteAlbum = expected.record.noteAlbum ?? ""
    #expect(!RecordChanges.metadataDirty(record: expected.record, draft: draft, photos: images))
}

@Test @MainActor func existingPhotoRemovalKeepsOriginalIndexAndRemapsBindings() throws {
    let expected = try detailCase("photos")
    let model = RecordEntryModel(record: expected.record, catalog: CatalogService(clientProvider: { nil }),
                                 modules: EntryModules(Modules(.object([]))))
    model.removePhoto(try #require(model.photos.first?.id))
    let jpeg = Data([0xff, 0xd8, 0xff])
    let added = EntryPhoto(state: .ready(jpeg))
    model.photos.append(added)
    let ref = String(repeating: "23", count: 16)
    let staged = try RecordChanges.metadata(record: expected.record, draft: model.draft, photos: model.photos,
                                            uploads: [added.id: ref])
    check(staged, expected)
    let offline = try RecordChanges.metadata(record: expected.record, draft: model.draft, photos: model.photos)
    let body = try JSONValue(data: offline.body)
    #expect(body["photos"] == .array([.number("1"), .string("data:image/jpeg;base64,/9j/")]))
    #expect(body["packaging"]?["photos"]?["front"] == nil)
    #expect(body["packaging"]?["photos"]?["disc"]?.intValue == 0)
}

@Test @MainActor func coverCanBeSavedWithoutRewritingReleaseOrPhotos() throws {
    let expected = try detailCase("cover")
    let request = try JSONValue(data: Data(expected.body.utf8))
    var draft = RecordDraft(record: expected.record)
    draft.cover = request["cover"]?.stringValue
    draft.coverSource = request["coverSource"]
    let photos = RecordEntryModel.existingPhotos(expected.record)
    check(try RecordChanges.metadata(record: expected.record, draft: draft, photos: photos), expected)
}

@Test func quickCorrectionTrimsInputAndKeepsReleaseAssociation() throws {
    let expected = try detailCase("correction")
    let change = try RecordChanges.correction(record: expected.record, title: " Wish You Were Here (Demo) ",
                                              catalogNumber: " TOCP-0002 ")
    check(change, expected)
    #expect(!RecordChanges.correctionDirty(record: expected.record, title: expected.record.title ?? "",
                                           catalogNumber: expected.record.releaseInfo?.catalogNumber ?? ""))
    #expect(throws: RecordEntryError.incomplete([.title])) {
        try RecordChanges.correction(record: expected.record, title: " ", catalogNumber: "TOCP-0002")
    }
}

@Test func purchaseRepricesOnlyWhenConversionInputsChange() throws {
    let expected = try detailCase("purchase")
    var draft = RecordDraft(record: expected.record)
    #expect(!RecordChanges.purchaseDirty(record: expected.record, draft: draft))
    draft.fees = "10.20"
    let fees = try RecordChanges.purchase(record: expected.record, draft: draft)
    #expect(try JSONValue(data: fees.body)["actual"] == nil)
    draft.price = "1150"
    draft.date = "2026-09-26"
    draft.location = "示例唱片行"
    draft.buyPostage = "180"
    draft.coupon = "100"
    check(try RecordChanges.purchase(record: expected.record, draft: draft), expected)
    #expect(RecordChanges.purchaseTarget(path: fees.path, body: fees.body) == expected.record.id)
}

@Test(arguments: [true, false]) func favoriteUsesTheSameCopyIDAndBoolean(liked: Bool) throws {
    let expected = try detailCase(liked ? "favorite" : "unfavorite")
    check(try RecordChanges.favorite(recordID: #require(expected.record.id), liked: liked), expected)
}

@Test func musicBrainzFillPreservesEnteredFieldsAndExistingTracks() throws {
    let base = try JSONValue(data: Data(#"{"matrix":"刻码","label":"","media":[{"position":1}]}"#.utf8))
    let fresh = try JSONValue(data: Data(#"{"matrix":"其他","label":"示例厂牌","media":[{"position":2}],"discCount":"1"}"#.utf8))
    let merged = fillMissingRelease(base, from: fresh)
    #expect(merged["matrix"] == base["matrix"])
    #expect(merged["media"] == base["media"])
    #expect(merged["label"] == fresh["label"])
    #expect(merged["discCount"] == fresh["discCount"])
}

@Test func coverURLImportAcceptsOnlyImageProviderHosts() {
    #expect(CoverImportURL.token(" https://f4.bcbits.com/img/a.jpeg ") == "https://f4.bcbits.com/img/a.jpeg")
    #expect(CoverImportURL.token("https://archive.org/image.png") != nil)
    #expect(CoverImportURL.token("https://archive.org.example.test/image.png") == nil)
    #expect(CoverImportURL.token("https://archive.org@example.test/image.png") == nil)
    #expect(CoverImportURL.token("http://archive.org/image.png") == nil)
}

@Test @MainActor func deletingTheLastSavedPhotosSendsAnExplicitEmptyArray() throws {
    let expected = try detailCase("photos")
    let model = RecordEntryModel(record: expected.record, catalog: CatalogService(clientProvider: { nil }),
                                 modules: EntryModules(Modules(.object([]))))
    for photo in model.photos { model.removePhoto(photo.id) }
    let request = try RecordChanges.metadata(record: expected.record, draft: model.draft, photos: model.photos)
    let body = try JSONValue(data: request.body)
    #expect(body["photos"] == .array([]))
    #expect(body["packaging"]?["photos"]?.objectMembers?.isEmpty == true)
}
