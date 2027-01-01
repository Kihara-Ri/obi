import XCTest
import ObiCore

final class ListingLinesTests: XCTestCase {
    func testListingLines() {
        let body = "《晴天，收录。》主题曲，旋律轻快。\r\n日版，编号 A-1，日本制造，1CD，收录两曲。透明盒，附图册、海报。这份无侧标。"
        XCTAssertEqual(listingLines(body), ["《晴天，收录。》主题曲，旋律轻快。", "日版", "编号 A-1", "日本制造", "1CD", "收录两曲。", "透明盒", "附图册、海报。", "这份无侧标。"])
    }
}
