// 验证库存多词过滤、编号、条码与原行序。
import Foundation
import ObiCore
import Testing
@testable import Obi

@Test func searchesAlbumArtistCatalogAndBarcode() throws {
    let records = try [
        testRecord(#"{"id":"a","title":"Café at Night","artist":"北窗乐队","releaseInfo":{"catalogNumber":"EX-102 / EX-103","barcode":"0123456789012","barcodes":["00445566"]}}"#),
        testRecord(#"{"id":"b","title":"Night Window","artist":"Blue Band","releaseInfo":{"catalogNumber":"EX-104"}}"#),
        testRecord(#"{"id":"c","title":"Window","artist":"北窗乐队"}"#)
    ]
    #expect(ids("Night", in: records) == ["a", "b"])
    #expect(ids("CAFE 北窗", in: records) == ["a"])
    #expect(ids("ＥＸ－１０３", in: records) == ["a"])
    #expect(ids("0123456789012", in: records) == ["a"])
    #expect(ids("0044", in: records) == ["a"])
    #expect(ids("missing", in: records).isEmpty)
    #expect(ids("   ", in: records) == ["a", "b", "c"])
}

@Test func completeTransportNumberAvoidsNearMatches() throws {
    let records = try [
        testRecord(#"{"id":"a","label":"261209B-07"}"#),
        testRecord(#"{"id":"b","label":"261209B-08"}"#),
        testRecord(#"{"id":"c","label":"261209-07"}"#)
    ]
    #expect(ids("261209b07", in: records) == ["a"])
    #expect(ids("261209B", in: records) == ["a", "b"])
    #expect(ids("261209", in: records) == ["a", "b", "c"])
}

private func ids(_ query: String, in records: [Record]) -> [String] {
    InventorySearch.filter(records, query: query).compactMap(\.id)
}

func testRecord(_ source: String) throws -> Record {
    Record(try JSONValue(data: Data(source.utf8)))
}
