// 核对新增表单查询、去重、重试、取消与离线手动入口。
import Foundation
@testable import ObiEntry
import Synchronization
import Testing

@MainActor
func waitForEntry(_ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(3)
    while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
    try #require(condition())
}

@MainActor
func testEntry(_ stub: EntryHTTPStub, isOffline: @escaping @MainActor () -> Bool = { false }) -> RecordEntryModel {
    let defaults = UserDefaults(suiteName: "obi.entry.test.\(UUID().uuidString)")!
    return RecordEntryModel(catalog: stub.catalog, modules: .init(acquisition: true, circulation: true),
                            defaults: defaults, isOffline: isOffline)
}

@MainActor @Test func barcodeMissSwitchesModeAndSecondMissAllowsManual() async throws {
    let stub = try EntryHTTPStub { _ in .init(200, #"{"candidates":[],"sources":{"musicbrainz":"none"}}"#) }
    let entry = testEntry(stub)
    entry.enterManual(.manual)
    #expect(entry.entryKind == nil)
    #expect(await entry.scanBarcode("４００６３８１３３３９３１") == .none(note: ""))
    #expect(entry.mode == .catalog && entry.barcode == "4006381333931" && entry.catalogNumber.isEmpty)
    #expect(entry.flow.attempts == 1 && !entry.manualOffered)
    #expect(await entry.lookup() == nil)
    #expect(entry.statusText == "条码查不到，试试唱片编号（侧标或背面的编号，如 SRCL-1234）")
    entry.changeCatalogNumber("EX-101")
    #expect(await entry.lookup() == .none(note: ""))
    #expect(entry.manualOffered && entry.flow.attempts == 2)
    entry.enterManual(.unofficial)
    #expect(entry.entryKind == .unofficial && !entry.lockPending)
    #expect(entry.draft.releaseInfo.text("barcode") == "4006381333931")
    #expect(entry.draft.releaseInfo.text("catalogNumber") == "EX-101")
    entry.setTitle("示例专辑")
    entry.setEntryKind(.manual)
    #expect(entry.entryKind == .manual)
    entry.leaveManual()
    #expect(entry.entryKind == nil && entry.draft.title == "示例专辑" && entry.flow.attempts == 2)
}

@MainActor @Test func retriesReuseInFlightQueryAndCountOneFailure() async throws {
    let stub = try EntryHTTPStub { _ in .init(503) }
    let entry = testEntry(stub)
    entry.retryDelays = [.milliseconds(70), .milliseconds(70)]
    let first = Task { await entry.search(kind: .catalog, value: "EX-101") }
    try await waitForEntry { entry.statusText == "资料库没有答复，第 2 次重试…" }
    let second = Task { await entry.search(kind: .catalog, value: "EX-101") }
    try await waitForEntry { entry.statusText == "资料库没有答复，第 3 次重试…" }
    #expect(await first.value == .unavailable(note: ""))
    #expect(await second.value == .unavailable(note: ""))
    #expect(stub.requests("/api/catalog/number").count == 3)
    #expect(entry.flow.queries == ["catalog:EX-101"])
    #expect(entry.flow.attempts == 1)
}

@MainActor @Test func cancelDiscardsLateResponseAndMediumRepeatsSubmittedNumber() async throws {
    let stub = try EntryHTTPStub { request in
        let delay = request.body?.text("catalogNumber") == "OLD" ? 0.15 : 0
        return .init(200, #"{"candidates":[]}"#, delay: delay)
    }
    let entry = testEntry(stub)
    let stale = Task { await entry.search(kind: .catalog, value: "OLD") }
    try await waitForEntry { !stub.requests("/api/catalog/number").isEmpty }
    entry.cancelSearch()
    #expect(await stale.value == nil)
    #expect(entry.phase == .idle && entry.flow.attempts == 0)
    #expect(await entry.search(kind: .catalog, value: "NEW") == .none(note: ""))
    await entry.setLookupMedium(.vinyl)
    #expect(stub.requests("/api/catalog/number").compactMap { $0.body?.text("catalogNumber") } == ["OLD","NEW","NEW"])
    #expect(stub.requests("/api/catalog/number").last?.body?.text("medium") == "vinyl")
    #expect(entry.flow.attempts == 2)
}

@MainActor @Test func offlineAllowsOnlyPendingAndDoesNotRetry() async throws {
    let stub = try EntryHTTPStub { _ in .init(503) }
    let entry = testEntry(stub, isOffline: { true })
    #expect(entry.manualOffered && entry.isOffline)
    #expect(await entry.search(kind: .catalog, value: "EX-101") == .unavailable(note: ""))
    #expect(stub.requests().isEmpty && entry.flow.attempts == 1)
    entry.enterManual(.unofficial)
    #expect(entry.entryKind == .pending && entry.lockPending)
    entry.setEntryKind(.manual)
    #expect(entry.entryKind == .pending)
    #expect(entry.showCredits && entry.showCopyCard && entry.showMedium && entry.showRegion)
}

@MainActor @Test func offlineTransitionStopsRetryAfterTheFirstRequest() async throws {
    let offline = Mutex(false)
    let stub = try EntryHTTPStub { _ in
        offline.withLock { $0 = true }
        return .init(503)
    }
    let entry = testEntry(stub, isOffline: { offline.withLock { $0 } })
    #expect(await entry.search(kind: .catalog, value: "EX-101") == .unavailable(note: ""))
    #expect(stub.requests().count == 1 && entry.flow.attempts == 1)
}

@MainActor @Test func editingABarcodeCanReverifyExistingBinding() async throws {
    let stub = try EntryHTTPStub { request in
        switch request.path {
        case "/api/release-details": return .init(200, #"{"releaseInfo":{"format":"CD"}}"#)
        case "/api/catalog/barcode/verify": return .init(200, #"{"valid":true}"#)
        default: return .init(404)
        }
    }
    let entry = testEntry(stub)
    entry.setCover("/api/cover/existing.jpg")
    await entry.choose(makeCandidate("discogs-1", "JP", "2001"))
    entry.changeBarcode("4006381333931")
    #expect(entry.verification == .pending && entry.needs.contains(.release))
    #expect(identityOf(entry.draft.releaseInfo).isEmpty)
    try await waitForEntry { entry.verification == .verified }
    #expect(identityOf(entry.draft.releaseInfo) == "discogs-1")
    #expect(entry.draft.releaseInfo.text("barcode") == "4006381333931")
    #expect(stub.requests("/api/catalog/barcode/verify").count == 1)
    #expect(stub.requests("/api/catalog/barcode").isEmpty)
}

@Test(arguments: ["96385074", "036000291452", "4006381333931", "10012345000017"])
func barcodeCheckDigitsForAllLengths(_ barcode: String) { #expect(barcodeError(barcode).isEmpty) }

@Test func invalidBarcodesHaveDistinctMessages() {
    #expect(barcodeError("123") == "条码需 8、12、13 或 14 位数字")
    #expect(barcodeError("4006381333932") == "条码校验位不对，请核对是否输错了一位")
}

@MainActor @Test func typingCompleteBarcodeAutomaticallySearchesTheFinalEdit() async throws {
    let stub = try EntryHTTPStub { _ in .init(200, #"{"candidates":[]}"#) }
    let entry = testEntry(stub)
    entry.changeBarcode("400638")
    entry.changeBarcode("4006381333931")
    #expect(entry.verification == .pending)
    try await waitForEntry { entry.phase == .missed }
    #expect(entry.verification == .failed && entry.mode == .catalog)
    #expect(stub.requests("/api/catalog/barcode").map { $0.body?.text("barcode") } == ["4006381333931"])
}
