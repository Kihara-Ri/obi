// 导出按分取整再进元，缺成本和手填售价互相独立。卡片只缩写展示地区。
import Foundation
import PDFKit
import Testing
@testable import Obi

@Test func customerPricing() {
    func price(_ cost: Decimal?, _ ask: Decimal? = nil) -> ListPrice {
        ListPrice(cost: cost, ask: ask, rate: 15, fee: 10, profit: 50)
    }
    #expect(price(nil).shown == nil)
    #expect(price(nil).price == nil)
    #expect(price(nil, 78).price == 78)
    #expect(price(101).shown == 127)
    #expect(price(101).price == 177)
    #expect(price(101, 98).price == 98)
    #expect(price(0).price == 60)
    #expect(price(Decimal(string: "6.09")).shown == 17)
}

@Test func cardEditionLabels() {
    func label(_ country: String? = nil, _ codes: String? = nil, pending: Bool = false) -> String {
        ShelfLabels.edition(country: country, candidates: codes, legacy: "外版", pending: pending)
    }
    #expect(label("US") == "美国")
    #expect(label("JP", pending: true) == "地区待核对")
    #expect(label(nil, "AU / UK / US") == "澳大利亚 / 英国 / 美国")
    #expect(label(nil, "JP / US / GB / DE") == "多地区")
    #expect(label() == "地区待核对")
}

@Test func moreBackTracksEdgeSwipe() {
    #expect(!MoreSwipe.commits(distance: 120, velocity: 20, width: 400))
    #expect(MoreSwipe.commits(distance: 121, velocity: 20, width: 400))
    #expect(!MoreSwipe.commits(distance: 30, velocity: 720, width: 400))
    #expect(MoreSwipe.commits(distance: 31, velocity: 451, width: 400))
}


@MainActor @Test func pdfCanBeReopenedWithoutPrivateCosts() async throws {
    let missing = try testRecord(#"{"status":"domestic","date":"2026-09-30","cost":null}"#)
    let known = try testRecord(#"{"status":"overseas","date":"2026-09-29","cost":"0.10"}"#)
    let doc = StockRenderer(price: true, cost: false, photos: false, profit: 50, rate: 15, fee: 10, footer: "")
    let (file, omitted) = await doc.render([StockSection(id: "国内现货", rows: [missing]),
                                            StockSection(id: "海外", rows: [known])], covers: nil)
    #expect(!omitted)
    let url = try #require(file?.url)
    let pdf = try #require(PDFDocument(url: url))
    #expect(pdf.pageCount == 2)
    #expect(pdf.page(at: 0)?.string?.contains("询价") == true)
    #expect(pdf.page(at: 1)?.string?.contains("61") == true)
    #expect(pdf.string?.contains("成本") == false)
}
