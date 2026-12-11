// 对照 web/src/core/label-sheet.ts 用 PDFKit 检查标签文字、分页、格子与阅读顺序。
import Foundation
import ObiCore
import ObiFlow
import PDFKit
import Testing

@Test func labelsUseOnlyNumberedShipmentCopies() throws {
    let fixture = try FlowFixture.load()
    let initial = try #require(fixture["initial"])
    let ledger = try FlowFixture.snapshot(initial)
    let model = ShipmentReadModel(snapshot: ledger)
    let shipment = try #require(model.inTransit.first)
    let labels = LabelSheet.labels(for: shipment, in: model)
    #expect(labels.map(\.code) == ["260820-01", "260820-02", "260820-03"])
    #expect(labels.map(\.artist) == ["Kanye West", "周杰伦", "宇多田ヒカル"])
    #expect(LabelSheet.filename(batch: "260820") == "标签-260820.pdf")
    let id = try #require(shipment.items?.first?.recordId)
    let missing = ledger.records.map {
        $0["id"]?.stringValue == id ? FlowFixture.replacing($0, "label", with: .null) : $0
    }
    let incomplete = try FlowFixture.snapshot(initial, records: missing)
    #expect(LabelSheet.labels(for: shipment, in: .init(snapshot: incomplete)).map(\.code) == ["260820-02", "260820-03"])
}

@Test func labelPDFPreservesA4GridAndExtractableMultilingualTextAcrossPages() throws {
    let fixture = try FlowFixture.load()
    let records = try #require(fixture["initial"]?["records"]?.arrayValues).map(Record.init)
    // 用固定样本的真实标题测量排版，编号只作为 PDF 几何测试输入。
    let labels = records.prefix(25).enumerated().map { index, record in
        ShipmentLabel(code: "260926B-\(index + 1)", artist: record.artist ?? "", title: record.title ?? "")
    }
    let document = try #require(PDFDocument(data: LabelSheet.render(Array(labels.reversed()))))
    #expect(document.pageCount == 2)
    #expect(LabelSheet.labelsPerPage == 24 && LabelSheet.pageCount(for: labels.count) == 2)
    #expect(LabelSheet.cell(at: 24) == nil)
    for pageIndex in 0..<document.pageCount {
        let page = try #require(document.page(at: pageIndex))
        let bounds = page.bounds(for: .mediaBox)
        #expect(abs(bounds.width - 210 * 72 / 25.4) < 0.03)
        #expect(abs(bounds.height - 297 * 72 / 25.4) < 0.03)
        let start = pageIndex * 24
        for (index, label) in labels.dropFirst(start).prefix(24).enumerated() {
            let cell = try #require(LabelSheet.cell(at: index))
            #expect(abs(cell.width - 70 * 72 / 25.4) < 0.01)
            #expect(abs(cell.height - 37.125 * 72 / 25.4) < 0.01)
            let text = page.selection(for: cell)?.string ?? ""
            #expect(text.split(whereSeparator: \.isWhitespace).contains(Substring(label.code)), "第 \(pageIndex + 1) 页第 \(index + 1) 格")
        }
    }
    let first = try #require(document.page(at: 0)?.string)
    #expect(first.contains("Pink Floyd"))
    #expect(first.contains("The Dark Side of the Moon"))
    #expect(first.contains("關淑怡"))
    #expect(first.contains("夏草が邪魔をする"))
    #expect(throws: LabelSheetError.self) { try LabelSheet.render([]) }
}
