// 收藏与关联的边界样例，对照 web/src/core/work-ownership.ts 和 forms/ArtistDrawer.tsx。
import Foundation
import ObiCore
import Testing
@testable import ObiArtist

private func snapshot(_ records: String, settings: String = "{}") throws -> LedgerSnapshot {
    let data = Data("""
    {"reset":true,"cursor":"sample","epoch":"sample","version":1,
      "put":{"records":\(records),"sales":[],"shipments":[]},"drop":{"records":[],"sales":[],"shipments":[]},
      "settings":\(settings),"modules":{},"service":{},"audit":[]}
    """.utf8)
    var snapshot = LedgerSnapshot()
    try snapshot.apply(SyncChanges(data: data))
    return snapshot
}

@Test func artistCollectionCountsCopiesByWebStatusAndExactName() throws {
    let ledger = try snapshot("""
    [{"id":"domestic","artist":"Á","status":"domestic","cover":"/first"},
     {"id":"overseas","artist":"Á","status":"overseas","cover":"/first"},
     {"id":"transit","artist":"Á","status":"transit","cover":"/second"},
     {"id":"shipping","artist":"Á","status":"shipping"},
     {"id":"sold","artist":"Á","status":"sold"},
     {"id":"trash","artist":"Á","status":"trash"},
     {"id":"other","artist":"A\u{0301}","status":"domestic"}]
    """)
    let collection = ArtistCollection(name: "Á", snapshot: ledger)
    #expect(collection.copies.map(\.id) == ["domestic", "overseas", "transit", "shipping", "sold"])
    #expect(collection.holding == 3)
    #expect(collection.shipping == 1)
    #expect(collection.sold == 1)
    #expect(collection.coverPaths == ["/first", "/second"])
}

@Test func artistOwnershipSeparatesCopiesFromSuggestionsAndFiltersAcrossCategories() throws {
    let ledger = try snapshot("""
    [{"id":"sold","artist":"Artist","title":"Owned","status":"sold"},
     {"id":"same","artist":"Artist","title":"Ｆｉｒｓｔ　Ａｌｂｕｍ","status":"domestic"},
     {"id":"stale","artist":"Artist","title":"Renamed","status":"domestic"},
     {"id":"ambiguous","artist":"Artist","title":"Twins","status":"domestic"},
     {"id":"hidden","artist":"Artist","title":"Unknown","status":"domestic"},
     {"id":"punctuation","artist":"Artist","title":"First Album!","status":"domestic"}]
    """)
    let page = try ArtistCatalogPage(data: Data("""
    {"works":[{"mbid":"owned","title":"Owned"},{"mbid":"suggested","title":"First Album","category":"ep"},
      {"mbid":"tw1","title":"Twins"},{"mbid":"tw2","title":"Twins"}]}
    """.utf8))
    let checks = try ArtistReleaseChecks(data: Data("""
    {"workLinks":{"sold":{"releaseGroupMbid":"owned","state":"release"},
      "stale":{"releaseGroupMbid":"owned","state":"stale"},
      "hidden":{"releaseGroupMbid":"not-loaded","state":"confirmed"}},
      "copyChecks":{"same":"ambiguous"}}
    """.utf8))
    let copies = ArtistCollection(name: "Artist", snapshot: ledger).copies
    let loading = ArtistOwnership(works: page.works, copies: copies, verification: checks, complete: false)
    let done = ArtistOwnership(works: page.works, copies: copies, verification: checks, complete: true)
    #expect(done.ownedCount == 1 && done.pendingCount == 2)
    #expect(done.forWork("owned").wasOwned)
    #expect(done.forWork("owned").pending.first?.changed == true)
    #expect(done.forWork("suggested").pending.first?.check == "ambiguous")
    #expect(done.forWork("tw1").pending.isEmpty && done.forWork("tw2").pending.isEmpty)
    #expect(loading.unlinked.map(\.id) == ["same", "stale", "ambiguous", "punctuation"])
    #expect(done.unlinked.map(\.id) == ["same", "stale", "ambiguous", "hidden", "punctuation"])
    #expect(done.filtered(page.works, by: .owned, picking: false).map(\.id) == ["owned"])
    #expect(done.filtered(page.works, by: .pending, picking: false).map(\.id) == ["owned", "suggested"])
    #expect(done.filtered(page.works, by: .owned, picking: true) == page.works)
}

@Test func artistWritesUsePersistedManualExpectationOverReleaseMatches() throws {
    let ledger = try snapshot("[]", settings: """
    {"record-work-links-v1":{"stale":{"releaseGroupMbid":"manual"}}}
    """)
    let checks = try ArtistReleaseChecks(data: Data("""
    {"workLinks":{"stale":{"releaseGroupMbid":"exact","state":"release"},
    "derived":{"releaseGroupMbid":"exact","state":"release"},
    "confirmed":{"releaseGroupMbid":"manual","state":"confirmed"}}}
    """.utf8))
    #expect(ArtistWrite.expectedWork(for: "stale", snapshot: ledger, checks: checks) == "manual")
    #expect(ArtistWrite.expectedWork(for: "derived", snapshot: ledger, checks: checks) == nil)
    #expect(ArtistWrite.expectedWork(for: "confirmed", snapshot: ledger, checks: checks) == "manual")
}
