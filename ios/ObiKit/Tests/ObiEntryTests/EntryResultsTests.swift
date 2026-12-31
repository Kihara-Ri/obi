// 核对返回上次结果、单库重试，以及改选版本时换掉自动配的封面。
import Foundation
@testable import ObiEntry
import Testing

private let twoResults = #"""
{"candidates":[{"id":"discogs-1","title":"A","releaseInfo":{"catalogNumber":"EX-101","format":"CD"}},
{"id":"discogs-2","title":"A","releaseInfo":{"catalogNumber":"EX-101","format":"CD","country":"JP"}}],
"sources":{"musicbrainz":"found","discogs":"Discogs 暂时不可用"}}
"""#

@MainActor @Test func pickedVersionCanGoBackWithoutQueryingAgain() async throws {
    let stub = try EntryHTTPStub { request in
        request.path == "/api/catalog/number" ? .init(200, twoResults) : .init(404)
    }
    let entry = testEntry(stub)
    await entry.search(kind: .catalog, value: "EX-101")
    let listed = entry.candidates
    await entry.choose(listed[0])
    #expect(entry.candidates.isEmpty && entry.previous?.chosen == listed[0].id)
    #expect(entry.coverWanted == 1)
    entry.backToResults()
    #expect(entry.candidates == listed && entry.phase == .choosing)
    entry.keepChosen()
    #expect(entry.candidates.isEmpty && entry.phase == .bound)
    #expect(stub.requests("/api/catalog/number").count == 1)
    entry.changeCatalogNumber("EX-102")
    #expect(entry.previous == nil && entry.sourceRows.isEmpty)
}

@MainActor @Test func retryingOneSourceSendsItsName() async throws {
    let stub = try EntryHTTPStub { _ in .init(200, twoResults) }
    let entry = testEntry(stub)
    await entry.search(kind: .catalog, value: "EX-101")
    #expect(entry.sourceRows.map(\.key) == ["musicbrainz", "discogs"])
    await entry.retrySource("discogs")
    #expect(stub.requests("/api/catalog/number").last?.body?.text("source") == "discogs")
    #expect(entry.retryingSource.isEmpty && entry.phase == .choosing)
}
