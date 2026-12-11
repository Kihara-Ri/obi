// 核对生产艺人写入的正文字节与读取字段，对照 web/src/core/artists.ts。
import Foundation
import ObiCore
import Testing
@testable import ObiArtist

@Test func artistWritesMatchProductionContracts() throws {
    let url = try #require(Bundle.module.url(forResource: "artist-writes", withExtension: "json", subdirectory: "Fixtures"))
    let root = try JSONValue(data: Data(contentsOf: url))
    let record = Record(try #require(root["record"]))
    let copy = ArtistCopy(id: try #require(record.id), record: record)
    let artist = try #require(record.artist)

    for test in try #require(root["cases"]?.arrayValues) {
        let original = try #require(test["bodyUTF8"]?.stringValue)
        let body = try JSONValue(data: Data(original.utf8))
        let path = try #require(test["path"]?.stringValue)
        let write = try #require(ArtistWrite.allCases.first { $0.path == path })
        let generated = switch write {
        case .bind:
            try ArtistWrite.bind(name: artist, id: #require(body["artistMbid"]?.stringValue),
                                 expected: body["expectedArtistMbid"]?.stringValue)
        case .link:
            try ArtistWrite.link(name: artist, copy: copy, workID: #require(body["releaseGroupMbid"]?.stringValue),
                                 expected: body["expectedReleaseGroupMbid"]?.stringValue)
        case .unlink:
            try ArtistWrite.unlink(copyID: copy.id, expected: #require(body["expectedReleaseGroupMbid"]?.stringValue))
        }
        #expect(generated == Data(original.utf8), Comment(rawValue: test["name"]?.stringValue ?? ""))
    }
}

@Test func artistReadsPreserveUnknownFieldsAndDatePrecision() throws {
    let profile = try ArtistProfileResponse(data: Data("""
    {"status":"bound","identities":{"artistMbid":"artist"},"profile":{
      "name":"Name","type":"Group","lifeSpan":{"begin":"1970","end":null,"ended":null},
      "area":"Japan","aliases":["別名"],"genres":["rock"],"extension":900719925474099312345},
      "sourceState":{"fetchedAt":"2026-12-12T00:00:00","cache":"stale","refreshSuggested":true},
      "workLinks":{"copy":{"releaseGroupMbid":"work","state":"release"}},"pendingReleaseChecks":2}
    """.utf8))
    #expect(profile.isBound && profile.identityID == "artist")
    #expect(profile.profile?.begin == "1970")
    #expect(profile.profile?.end == nil)
    #expect(profile.profile?.aliases == ["別名"])
    #expect(profile.profile?.json["extension"] == .number("900719925474099312345"))
    #expect(profile.source.cache == "stale")
    #expect(profile.verification.link(for: "copy")?.isExact == true)
    #expect(profile.verification.pending == 2)

    let resolved = try ArtistResolveResponse(data: Data("""
    {"status":"ambiguous","candidates":[{"mbid":"artist","name":"Name","hasEvidence":false,"extension":{"new":true}}],
     "searchCount":8,"evidenceComplete":false}
    """.utf8))
    #expect(resolved.candidates.first?.hasEvidence == false)
    #expect(resolved.candidates.first?.json["extension"]?["new"] == .bool(true))
    #expect(resolved.searchCount == 8)

    let page = try ArtistCatalogPage(data: Data("""
    {"artistMbid":"artist","offset":0,"returned":1,"total":1,"complete":true,"works":[
      {"mbid":"00000000-0000-4000-8000-000000000503","title":"Title","category":"new category","firstReleaseDate":"2020-03",
       "sourceUrl":"https://musicbrainz.org/release-group/00000000-0000-4000-8000-000000000503","new":[1.00]}]}
    """.utf8))
    let work = try #require(page.works.first)
    #expect(work.category == .other)
    #expect(work.firstReleaseDate == "2020-03")
    #expect(work.json["new"]?[0] == .number("1.00"))
    #expect(work.artworkPath == "/api/artists/artwork/00000000-0000-4000-8000-000000000503")
    #expect(work.sourceURL?.host() == "musicbrainz.org")
}

@Test func artistCatalogRoundMergesProgressAndUsesAuthoritativeCompletePage() throws {
    var round = ArtistCatalogRound()
    let page = try ArtistCatalogPage(data: Data("""
      {"artistMbid":"artist","roundId":"round","offset":0,"nextOffset":1,"returned":1,
       "works":[{"mbid":"first","title":"First"}],"complete":false}
      """.utf8))
    #expect(try round.accept(page, identity: "artist") == 1)
    #expect(round.id == "round")
    #expect(round.works.map(\.id) == ["first"])
    round.offset = 1
    let result = try ArtistCatalogPage(data: Data("""
      {"artistMbid":"artist","offset":1,"returned":2,"works":[
       {"mbid":"first","title":"First"},{"mbid":"second","title":"Second","firstReleaseDate":"1970"}],"complete":true}
      """.utf8))
    #expect(throws: ArtistReadError.identityChanged) { try round.accept(result, identity: "other") }
    #expect(try round.accept(result, identity: "artist") == nil)
    #expect(round.works.map(\.id) == ["second", "first"])
}
