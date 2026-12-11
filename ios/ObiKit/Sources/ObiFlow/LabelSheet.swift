// 运输标签的 A4 版面与矢量 PDF，对照 web/src/core/label-sheet.ts 和 web/src/forms/LabelSheetForm.tsx。
import CoreGraphics
import CoreText
import Foundation
import ObiCore

/// 标签的三行内容。
public struct ShipmentLabel: Equatable, Sendable {
    /// 服务器分配的完整副本编号。
    public let code: String
    /// 艺人。
    public let artist: String
    /// 专辑名。
    public let title: String

    /// 创建一张标签。
    public init(code: String, artist: String, title: String) {
        self.code = code
        self.artist = artist
        self.title = title
    }
}

/// 标签生成时的可显示错误。
public enum LabelSheetError: LocalizedError {
    /// 包裹没有带编号的副本。
    case empty
    /// 无法创建 PDF。
    case generationFailed

    /// 与标签表单对应的中文提示。
    public var errorDescription: String? {
        switch self {
        case .empty: "没有可打印的编号"
        case .generationFailed: "标签生成失败"
        }
    }
}

/// A4、无页边距、3 列 8 行的运输标签。
public enum LabelSheet {
    private static let columns = 3
    private static let rows = 8
    private static let pointsPerMM: CGFloat = 72 / 25.4
    private static let padding: CGFloat = 5 * pointsPerMM
    private static let textSize: CGFloat = 3.2 * pointsPerMM

    /// 每页 24 格。
    public static var labelsPerPage: Int { columns * rows }
    /// A4 的 PDF 页面尺寸，以点为单位。
    public static var pageSize: CGSize { CGSize(width: 210 * pointsPerMM, height: 297 * pointsPerMM) }

    /// 标签总页数。
    public static func pageCount(for count: Int) -> Int {
        guard count > 0 else { return 0 }
        return 1 + (count - 1) / labelsPerPage
    }

    /// 打印时沿用网页版纸张和缩放说明。
    public static func instructions(count: Int) -> String {
        let pages = pageCount(for: count)
        let pagination = pages > 1 ? "，\(pages) 页" : ""
        return "A4 不干胶 3 × 8 格（70 × 37 毫米）· \(count) 张\(pagination)。打印时选「实际大小」，不要缩放。"
    }

    /// 取包裹成员中有编号的副本，按网页的编号自然顺序排列。
    public static func labels(for shipment: Shipment, in model: ShipmentReadModel) -> [ShipmentLabel] {
        sorted(model.copies(in: shipment).compactMap { copy in
            guard let code = copy.record.label, !code.isEmpty else { return nil }
            return .init(code: code, artist: copy.record.artist ?? "", title: copy.record.title ?? "")
        })
    }

    /// 用于系统分享、存储或打印的文件名。
    public static func filename(batch: String) -> String { "标签-\(batch).pdf" }

    /// 返回一页上的格子，PDF 坐标从左下角起，格子按阅读顺序编号。
    public static func cell(at index: Int) -> CGRect? {
        guard (0..<labelsPerPage).contains(index) else { return nil }
        let width = pageSize.width / CGFloat(columns)
        let height = pageSize.height / CGFloat(rows)
        return CGRect(x: CGFloat(index % columns) * width, y: CGFloat(rows - 1 - index / columns) * height,
                      width: width, height: height)
    }

    /// 生成保留可检索文字的 PDF，调用方可交给系统分享或打印。
    public static func render(_ labels: [ShipmentLabel]) throws -> Data {
        guard !labels.isEmpty else { throw LabelSheetError.empty }
        let labels = sorted(labels)
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: pageSize)
        guard let consumer = CGDataConsumer(data: data),
              let context = CGContext(consumer: consumer, mediaBox: &box,
                                      [kCGPDFContextTitle: "运输标签"] as CFDictionary) else {
            throw LabelSheetError.generationFailed
        }
        for start in stride(from: 0, to: labels.count, by: labelsPerPage) {
            context.beginPDFPage(nil)
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(box)
            for (index, label) in labels[start..<min(start + labelsPerPage, labels.count)].enumerated() {
                if let cell = cell(at: index) { draw(label, in: cell, using: context) }
            }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    private static func sorted(_ labels: [ShipmentLabel]) -> [ShipmentLabel] {
        labels.sorted {
            $0.code.compare($1.code, options: .numeric, locale: Locale(identifier: "en")) == .orderedAscending
        }
    }

    private static func draw(_ label: ShipmentLabel, in cell: CGRect, using context: CGContext) {
        // 线宽和内缩各对应网页画布 2 px 与 1 px，印刷灰度取 --print-* 的明度。
        context.setStrokeColor(gray: 0.90, alpha: 1)
        context.setLineWidth(pointsPerMM / 5)
        context.stroke(cell.insetBy(dx: pointsPerMM / 10, dy: pointsPerMM / 10))
        let maxWidth = cell.width - 2 * padding
        var size: CGFloat = 9
        var code = line(label.code, size: size * pointsPerMM, weight: 0.6)
        while size > 5 && width(code) > maxWidth {
            size -= 0.5
            code = line(label.code, size: size * pointsPerMM, weight: 0.6)
        }
        let top = cell.midY + (size + 3 + 3.2 + 1.6 + 3.2) * pointsPerMM / 2
        let x = cell.minX + padding
        draw(code, x: x, top: top, width: maxWidth, context: context)
        draw(fitted(label.artist, width: maxWidth, weight: 0.3, gray: 0.14), x: x,
             top: top - (size + 3) * pointsPerMM, width: maxWidth, context: context)
        draw(fitted(label.title, width: maxWidth, weight: 0, gray: 0.41), x: x,
             top: top - (size + 3 + 3.2 + 1.6) * pointsPerMM, width: maxWidth, context: context)
    }

    private static func line(_ text: String, size: CGFloat, weight: CGFloat, gray: CGFloat = 0.14) -> CTLine {
        let system = CTFontCreateUIFontForLanguage(.system, size, nil)!
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(system),
            [kCTFontTraitsAttribute: [kCTFontWeightTrait: weight]] as CFDictionary)
        let font = CTFontCreateWithFontDescriptor(descriptor, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): font,
            .init(kCTForegroundColorAttributeName as String): CGColor(gray: gray, alpha: 1),
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    private static func width(_ line: CTLine) -> CGFloat { CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) }

    private static func fitted(_ text: String, width maxWidth: CGFloat, weight: CGFloat, gray: CGFloat) -> CTLine {
        let full = line(text, size: textSize, weight: weight, gray: gray)
        if width(full) <= maxWidth { return full }
        let ellipsis = line("…", size: textSize, weight: weight, gray: gray)
        return CTLineCreateTruncatedLine(full, maxWidth, .end, ellipsis) ?? ellipsis
    }

    private static func draw(_ line: CTLine, x: CGFloat, top: CGFloat, width maxWidth: CGFloat, context: CGContext) {
        var ascent: CGFloat = 0
        CTLineGetTypographicBounds(line, &ascent, nil, nil)
        let scale = width(line) > maxWidth ? maxWidth / width(line) : 1
        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: x, y: top - ascent)
        context.scaleBy(x: scale, y: 1)
        context.textPosition = .zero
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
