// 核对并排按钮的宽度分配：平分整行，内容较宽的那项不被压缩。
import CoreGraphics
import Testing
@testable import Obi

@Test func fitRowSharesWidthEvenly() {
    #expect(FitRow.shares([50, 30, 30, 50], in: 321, gap: 7) == [75, 75, 75, 75])
}

@Test func fitRowKeepsWideItemReadable() {
    let widths = FitRow.shares([20, 120, 20], in: 214, gap: 7)
    #expect(widths == [40, 120, 40])
    #expect(FitRow.rowWidth(widths, gap: 7) == 214)
}

@Test func fitRowHandlesSingleAndEmptyRows() {
    #expect(FitRow.shares([40], in: 100, gap: 7) == [100])
    #expect(FitRow.shares([], in: 100, gap: 7).isEmpty)
    #expect(FitRow.rowWidth([], gap: 7) == 0)
}
