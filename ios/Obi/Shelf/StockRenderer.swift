// 按页绘制清单，图片沿用同一账户的版本化缩略图，不写入相册或账本。
import ObiCore
import ObiTrade
import UIKit

@MainActor struct StockRenderer {
    let price, cost, photos: Bool
    let profit, rate, fee: Decimal
    let footer: String

    var customer: CustomerList? = nil
    func pricing(_ row: Record) -> ListPrice {
        ListPrice(cost: row.cost?.decimal, ask: row.askPrice?.decimal, rate: rate, fee: fee, profit: profit)
    }

    func render(_ sections: [StockSection], covers: CoverLoader?) async -> (SharedFile?, Bool) {
        let date = TradeRules.today()
        let heading = customer?.name ?? "唱片一览"
        let pending = customer == nil ? "询价" : "待定"
        var missing = false
        var page = 0
        // 每页的绘制上下文不可跨 await，先读图，再逐页合成。
        let output = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let consumer = CGDataConsumer(data: output),
              let document = CGContext(consumer: consumer, mediaBox: &box, nil) else { return (nil, true) }
        func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ size: CGFloat) {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            (value as NSString).draw(in: CGRect(x: x, y: y, width: width, height: size + 7),
                withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: size >= 14 ? .bold : .regular),
                                 .foregroundColor: UIColor.black, .paragraphStyle: style])
        }
        for section in sections {
            let step = photos && section.rows.contains { ($0.photoCount ?? 0) > 0 } ? 5 : customer == nil ? 8 : 7
            for start in stride(from: 0, to: section.rows.count, by: step) {
                let rows = section.rows.dropFirst(start).prefix(step)
                var images = [[UIImage?]]()
                for row in rows {
                    var refs: [ArtworkReference?] = [row.cover.map(ArtworkReference.cover)]
                    if photos {
                        for index in 0..<max(0, min(row.photoCount ?? 0, 9)) {
                            refs.append(.photo(recordID: row.id ?? "", index: index, revision: row.photoRevision ?? 0))
                        }
                    }
                    var loaded = [UIImage?]()
                    for ref in refs {
                        guard !Task.isCancelled else { document.closePDF(); return (nil, false) }
                        let image = if let ref { try? await covers?.image(for: ref) } else { nil as UIImage? }
                        if ref != nil && image == nil { missing = true }
                        loaded.append(image)
                    }
                    images.append(loaded)
                }
                page += 1
                document.beginPDFPage(nil)
                document.translateBy(x: 0, y: 792)
                document.scaleBy(x: 1, y: -1)
                UIGraphicsPushContext(document)
                text(heading, 32, 24, 430, 22)
                text(date, 470, 30, 110, 13)
                text("\(section.id) · \(section.rows.count) 张", 32, 62, 500, 15)
                for (i, row) in rows.enumerated() {
                    let y = CGFloat(98 + i * (step == 5 ? 130 : 81))
                    text(row.title ?? "", 108, y, 340, 15)
                    text(row.artist ?? "", 108, y+22, 340, 13)
                    let meta = ShelfLabels(row).tags.filter { !$0.contains("待核对") }.joined(separator: " · ")
                    let key = row.id ?? row.json["reserveItem"]?.stringValue ?? ""
                    let description = customer?.requirements[key] ?? meta
                    text(description, 108, y+44, 340, 11)
                    let p = pricing(row)
                    if price { text(p.price.map { "¥\($0)" } ?? pending, 460, y, 130, 15) }
                    if cost { text(p.shown.map { "成本 ¥\($0)" } ?? "成本 " + pending, 460, y+23, 130, 12) }
                    if let deposit = customer?.deposits[key], deposit > 0 { text("定金 ¥\(deposit)", 460, y+44, 130, 11) }
                    for (j, image) in images[i].enumerated() {
                        guard let image else { continue }
                        let side: CGFloat = j == 0 ? 62 : 48
                        let x = j == 0 ? 32 : CGFloat(32 + (j-1)*59)
                        let scale = side / max(image.size.width, image.size.height)
                        image.draw(in: CGRect(x: x, y: j == 0 ? y : y+68,
                                              width: image.size.width * scale, height: image.size.height * scale))
                    }
                }
                if let customer, section.id == sections.last?.id, start + step >= section.rows.count {
                    text(customer.totals(self).map { $0.label + "  " + $0.value }.joined(separator: "    "), 32, 710, 548, 13)
                }
                text(footer, 32, 758, 480, 11)
                text("\(page)", 552, 758, 40, 11)
                UIGraphicsPopContext()
                document.endPDFPage()
            }
        }
        document.closePDF()
        let safe = heading.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|")).joined(separator: " ")
        return (try? SharedFile(data: output as Data, name: "\(safe)-\(date).pdf"), missing)
    }
}
