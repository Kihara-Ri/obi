// 覆盖新增录入的候选采纳、包装修改、照片和保存入口。
import Foundation
import ObiCore
@testable import ObiEntry
import Testing
import UniformTypeIdentifiers

@MainActor @Test func selectionUsesSummaryOnFailureAndKeepsExistingCover() async throws {
    let stub = try EntryHTTPStub { _ in .init(503) }
    let entry = testEntry(stub)
    entry.setCover("/api/cover/existing.jpg", source: textFields(["provider":"upload"]))
    entry.setPackaging(label: "Jewel Case")
    entry.setRegion("JP")
    let candidate = ReleaseCandidate(makeCandidate("discogs-1", "  ", "2001", ["format": "LP", "packaging": "Gatefold Cover"]).json
        .withText("title", "[示例专辑]"))
    await entry.choose(candidate)
    #expect(entry.phase == .bound && !entry.busy && !entry.coverBusy)
    #expect(entry.draft.title == "示例专辑")
    #expect(entry.draft.packaging == nil && entry.draft.version == "Gatefold Jacket")
    #expect(entry.draft.cover == "/api/cover/existing.jpg" && entry.coverStatus == "保留现有封面")
    #expect(entry.message == "曲目详情暂不可用")
    #expect(entry.draft.pressing == "日版" && !entry.ask.region)
    #expect(!entry.showCredits && entry.needs.contains(.obi))
    #expect(stub.requests().map(\.path) == ["/api/release-details"])
}

@MainActor @Test func digitalSelectionKeepsPhysicalPackagingAndRequiresPhysicalFacts() async throws {
    let stub = try EntryHTTPStub { _ in .init(503) }
    let entry = testEntry(stub)
    entry.setPackaging(label: "Digipak")
    let prior = entry.draft.packaging
    await entry.choose(makeCandidate("itunes-2", "US", "2001", ["format": "Digital Media"]))
    #expect(entry.phase == .entry && entry.entryKind == .pending && entry.lockPending)
    #expect(identityOf(entry.draft.releaseInfo) == "itunes-2")
    #expect(entry.draft.version == "Digipak" && entry.draft.packaging == prior)
    #expect(entry.ask.medium && entry.ask.region)
    #expect(entry.needs.contains(.medium) && entry.needs.contains(.region))
    entry.setEntryKind(.manual)
    #expect(entry.entryKind == .pending)
    entry.chooseMedium(.cd)
    entry.setRegion("GB")
    #expect(entry.ask.medium && entry.ask.region)
    #expect(entry.physicalRegion == "GB" && entry.effectiveObi == "无侧标")
    #expect(!entry.needs.contains(.medium) && !entry.needs.contains(.region))
}

@MainActor @Test func matchingCoverAndReleaseDetailsStartTogether() async throws {
    let stub = try EntryHTTPStub { request in
        switch request.path {
        case "/api/release-details":
            return .init(200, #"{"releaseInfo":{"format":"","tracksExtra":[2]}}"#)
        case "/api/covers/fallback":
            return .init(200, #"{"candidate":null}"#)
        case "/api/covers/download":
            return .init(200, #"{"cover":"/api/cover/downloaded.jpg"}"#, delay: 0.4)
        default:
            return .init(404)
        }
    }
    let entry = testEntry(stub)
    let candidate = ReleaseCandidate(makeCandidate("discogs-1", "GB", "2001").json.withText("cover", "direct"))
    let pick = Task { await entry.choose(candidate) }
    try await waitForEntry { !stub.requests("/api/covers/fallback").isEmpty && !stub.requests("/api/release-details").isEmpty }
    try await waitForEntry { entry.phase == .bound }
    #expect(entry.coverBusy && entry.needs.contains(.cover))
    #expect(entry.physicalMedium == .cd)
    #expect(entry.draft.releaseInfo["tracksExtra"]?.arrayValues == [.number("2")])
    entry.setCover("/api/cover/manual.jpg")
    await pick.value
    #expect(entry.draft.cover == "/api/cover/manual.jpg")
    #expect(entry.coverStatus == "保留现有封面" && !entry.coverBusy)
}

@MainActor @Test func ndlExplicitConfirmationCanCarryScannedBarcode() async throws {
    let stub = try EntryHTTPStub { request in
        if request.path == "/api/catalog/barcode" { return .init(200, #"{"candidates":[]}"#) }
        return .init(200, #"{"releaseInfo":{"format":"CD","country":"JP"}}"#)
    }
    let entry = testEntry(stub)
    entry.setCover("/api/cover/existing.jpg")
    await entry.scanBarcode("4006381333931")
    let ndl = makeCandidate("ndl-1", "JP", "2001", ["barcode": ""])
    #expect(entry.confirmationBarcode(for: ndl) == "4006381333931")
    await entry.choose(ndl, confirmBarcode: true)
    #expect(entry.draft.releaseInfo.text("barcode") == "4006381333931")
    #expect(entry.draft.releaseInfo.text("barcodeConfirmedByUser") == "1")
    #expect(entry.showCredits)
}

@MainActor @Test func saveUsesPreferencesAndChecksPhotosAndEffectiveObi() async throws {
    let stub = try EntryHTTPStub { _ in .init(503) }
    let entry = testEntry(stub, isOffline: { true })
    let defaults = entry.defaults
    defer {
        defaults.removeObject(forKey: EntryPreferences.location)
        defaults.removeObject(forKey: EntryPreferences.currency)
    }
    #expect(entry.draft.currency == .jpy && entry.draft.status == "overseas")
    #expect(entry.draft.date.matches(#"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#))
    #expect(throws: RecordEntryError.self) { try entry.save() }
    entry.enterManual(.pending)
    entry.chooseMedium(.vinyl)
    entry.setTitle("示例")
    entry.setArtist("示例艺人")
    entry.setRegion("GB")
    entry.setPackaging(label: "Jewel Case")
    #expect(entry.needs.contains(.packaging))
    entry.setPackaging(label: "Single Jacket")
    #expect(entry.draft.packaging?["structure"] == nil)
    entry.setCurrency(.cny)
    entry.setPrice("0")
    entry.setLocation("示例店")
    entry.setStatus("domestic")
    let png = try makeImage(width: 24, height: 12, type: .png)
    entry.addPhotos([Data([0])] + Array(repeating: png, count: 10))
    #expect(entry.photos.count == 9)
    #expect(entry.notice == "一次最多再加 9 张")
    #expect(entry.needs == [.photos] && !entry.canSave)
    let front = entry.photos[1].id
    let back = try #require(entry.photos.last?.id)
    entry.setPackagingPhoto(role: "front", photoID: front)
    entry.setPackagingPhoto(role: "back", photoID: back)
    entry.movePhoto(back, to: 0)
    #expect(entry.photos[0].id == back)
    entry.removePhoto(front)
    #expect(entry.draft.packaging?["photos"]?["front"] == nil)
    #expect(entry.draft.packaging?["photos"]?["back"]?.intValue == 0)
    try await waitForEntry { entry.canSave }
    #expect(entry.photos.count == 8)
    #expect(entry.photos[1].state == .failed("图片解码失败"))
    let request = try entry.save()
    #expect(request.path == "/api/records" && request.summary == "新增 · 示例")
    let body = try JSONValue(data: request.body)
    #expect(body["obi"] == .string("无侧标"))
    #expect(body["photos"]?.arrayValues?.count == 7)
    #expect(body["packaging"]?["photos"]?["back"]?.intValue == 0)
    let next = RecordEntryModel(catalog: stub.catalog, modules: entry.modules, defaults: defaults, isOffline: { false })
    #expect(next.draft.currency == .cny && next.draft.status == "domestic")
    #expect(next.draft.location == "示例店")
    let off = RecordEntryModel(catalog: stub.catalog, modules: .init(acquisition: false, circulation: false),
                               defaults: defaults, isOffline: { false })
    #expect(off.draft.status == "domestic" && off.draft.date.isEmpty && off.draft.location.isEmpty)
}

@MainActor @Test func amountEntryAndCurrencySwitchUseTheWebIntegerRules() throws {
    let stub = try EntryHTTPStub { _ in .init(503) }
    let entry = testEntry(stub)
    entry.setPrice("0012.9")
    #expect(entry.draft.price == "12")
    entry.setPrice("")
    #expect(entry.draft.price.isEmpty)
    entry.setCurrency(.cny)
    entry.setPrice("0004.50")
    entry.setBuyPostage("1.5")
    entry.setCoupon("0.49")
    entry.setFees("0.50")
    #expect(entry.draft.price == "4.50")
    entry.setCurrency(.jpy)
    #expect(entry.draft.price == "5" && entry.draft.buyPostage == "2" && entry.draft.coupon == "0")
    #expect(entry.draft.fees == "0.50")
    #expect(entry.draft.status == "overseas")
}
