// 验证委托从目录选择到实际请求的来源字段、顺序与空定金，对照 web/src/forms/ReserveAlbums.tsx。
import Foundation
@testable import Obi
import ObiCatalog
import ObiCore
import ObiReserve
import Testing

@Test func catalogPicksKeepSourceIdentityAndPrecedeManualItems() throws {
    let title = "The Dark Side of the Moon"
    func album(source: String, cover: String) throws -> CatalogAlbum {
        let fields = ["id": "42", "title": title, "artist": "Pink Floyd", "year": "1973",
                      "kind": "album", "source": source, "cover": cover]
        return try JSONDecoder().decode(CatalogAlbum.self, from: JSONEncoder().encode(fields))
    }
    let musicbrainz = try album(source: "musicbrainz", cover: "https://example.com/cover.jpg")
    let discogs = try album(source: "discogs", cover: "")
    var selection = ReserveCatalogSelection()
    selection.toggle(musicbrainz)
    selection.toggle(discogs)
    selection.toggle(musicbrainz)
    selection.toggle(musicbrainz)
    selection.updateDeposit("20.50", for: ReserveCatalogPick.key(musicbrainz))
    var manual = ReserveAlbumInput()
    manual.title = "Wish You Were Here"
    let inputs = selection.inputs(manual: [ReserveAlbumInput(), manual])
    let newOrder = try ReserveAction.newOrder(.named("样本客户"), .init(), inputs).request(revision: 0)
    let rows = try #require(try JSONValue(data: newOrder.body)["items"]?.arrayValues)
    #expect(rows.map { $0["title"]?.stringValue } == [title, title, manual.title])
    #expect(rows.map { $0["source"]?.stringValue } == ["discogs", "musicbrainz", nil])
    #expect(rows[1]["artist"]?.stringValue == musicbrainz.artist)
    #expect(rows[1]["albumId"]?.stringValue == musicbrainz.id)
    #expect(rows[1]["year"]?.stringValue == musicbrainz.year)
    #expect(rows[1]["cover"]?.stringValue == musicbrainz.cover)
    #expect(rows[0]["deposit"]?.stringValue == "")
    #expect(rows[1]["deposit"]?.stringValue == "20.50")
    let me = ReserveLedger.mineID
    let wanted = try ReserveAction.addItems(personID: me, orderID: me, inputs).request(revision: 0)
    let wantedRows = try #require(try JSONValue(data: wanted.body)["items"]?.arrayValues)
    #expect(wantedRows.count == rows.count)
    #expect(wantedRows.allSatisfy { $0["deposit"] == nil })
}

@Test func artistWorkSelectionKeepsMusicBrainzIdentityWithoutAnInternalCoverURL() throws {
    let group = "01234567-89ab-cdef-0123-456789abcdef"
    let decoder = JSONDecoder()
    let artist = try decoder.decode(CatalogArtist.self, from: Data(#"{"mbid":"artist","name":"Pink Floyd"}"#.utf8))
    let work = try decoder.decode(CatalogWork.self, from: Data("""
        {"mbid":"\(group)","title":"Wish You Were Here","firstReleaseDate":"1975-09-12","category":"album"}
        """.utf8))
    let album = work.album(artist: artist)
    #expect(album.cover == CatalogArtwork.path(workID: group))
    let input = ReserveCatalogPick(album: album).input
    #expect(input.source == "musicbrainz" && input.albumID == group)
    #expect(input.year == "1975" && input.cover == "")
}
