// 放得下就排一行，放不下就竖排。代替 ViewThatFits：后者每次排版都重建两份内容，动画里每帧都会算。
import SwiftUI

struct FitRow: Layout {
    /// 一行时的间距。
    let gap: CGFloat
    /// 竖排时的间距。
    let lineGap: CGFloat
    /// 一行时平分整行宽度，用于并排按钮。否则按内容宽度排，文字基线对齐。
    var stretch = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let row = Self.rowWidth(ideal.map(\.width), gap: gap)
        guard fits(row, proposal.width) else {
            let sizes = subviews.map { $0.sizeThatFits(.init(width: proposal.width, height: nil)) }
            return CGSize(width: sizes.map(\.width).max() ?? 0,
                          height: Self.rowWidth(sizes.map(\.height), gap: lineGap))
        }
        let width = stretch ? max(row, proposal.replacingUnspecifiedDimensions(by: CGSize(width: row, height: 0)).width) : row
        let lines = baselines(subviews, ideal)
        return CGSize(width: width.isFinite ? width : row, height: zip(lines, ideal).map { $0 + $1.height }.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        guard fits(Self.rowWidth(ideal.map(\.width), gap: gap), proposal.width ?? bounds.width) else {
            var y = bounds.minY
            for item in subviews {
                let line = ProposedViewSize(width: bounds.width, height: nil)
                item.place(at: CGPoint(x: bounds.minX, y: y), proposal: line)
                y += item.sizeThatFits(line).height + lineGap
            }
            return
        }
        let widths = stretch ? Self.shares(ideal.map(\.width), in: bounds.width, gap: gap) : ideal.map(\.width)
        let lines = baselines(subviews, ideal)
        var x = bounds.minX
        for (index, item) in subviews.enumerated() {
            item.place(at: CGPoint(x: x, y: bounds.minY + lines[index]),
                       proposal: .init(width: widths[index], height: ideal[index].height))
            x += widths[index] + gap
        }
    }

    static func rowWidth(_ widths: [CGFloat], gap: CGFloat) -> CGFloat {
        widths.reduce(0, +) + gap * CGFloat(max(0, widths.count - 1))
    }

    /// 平分宽度。内容比平均值宽的先按内容给，剩下的再平分。
    static func shares(_ ideal: [CGFloat], in width: CGFloat, gap: CGFloat) -> [CGFloat] {
        var left = width - gap * CGFloat(max(0, ideal.count - 1)), result = ideal
        for (done, index) in ideal.indices.sorted(by: { ideal[$0] > ideal[$1] }).enumerated() {
            result[index] = max(ideal[index], left / CGFloat(ideal.count - done))
            left -= result[index]
        }
        return result
    }

    private func fits(_ row: CGFloat, _ width: CGFloat?) -> Bool { width.map { row <= $0 + 0.1 } ?? true }

    /// 每项要下移多少，才能让首行文字的基线齐平。按钮等高，不需要移动。
    private func baselines(_ items: Subviews, _ sizes: [CGSize]) -> [CGFloat] {
        guard !stretch else { return sizes.map { _ in 0 } }
        let lines = zip(items, sizes).map { $0.dimensions(in: .init($1))[VerticalAlignment.firstTextBaseline] }
        let deepest = lines.max() ?? 0
        return lines.map { deepest - $0 }
    }
}
