// 验证扫码交付窗口与照片条上限、索引语义。
import Foundation
import Testing
@testable import Obi

@Test func barcodeGateAcceptsOnlyASCIIDigitsAndPreservesLeadingZero() {
    var gate = BarcodeScanGate()
    let invalid: [String?] = [nil, "", " 1234", "12-34", "１２３４", "١٢٣٤", "123\n"]
    for payload in invalid {
        #expect(gate.accept(payload, at: .zero) == nil)
    }
    #expect(gate.accept("0123456789012", at: .zero) == "0123456789012")
    #expect(gate.accept("00012345", at: .zero) == "00012345")
}

@Test func barcodeGateBlocksEachValueForOneAndAHalfSeconds() {
    var gate = BarcodeScanGate()
    #expect(gate.accept("0123456789012", at: .zero) == "0123456789012")
    #expect(gate.accept("00012345", at: .milliseconds(500)) == "00012345")
    #expect(gate.accept("0123456789012", at: .milliseconds(1499)) == nil)
    #expect(gate.accept("0123456789012", at: .milliseconds(1500)) == "0123456789012")
    #expect(gate.accept("00012345", at: .milliseconds(1999)) == nil)
    #expect(gate.accept("00012345", at: .milliseconds(2000)) == "00012345")
}

@Test func photoCapacityClampsAtZero() {
    #expect(PhotoStripLayout.remaining(limit: 9, occupied: 0) == 9)
    #expect(PhotoStripLayout.remaining(limit: 9, occupied: 7) == 2)
    #expect(PhotoStripLayout.remaining(limit: 9, occupied: 9) == 0)
    #expect(PhotoStripLayout.remaining(limit: 9, occupied: 10) == 0)
    #expect(PhotoStripLayout.remaining(limit: 0, occupied: 0) == 0)
    #expect(PhotoStripLayout.remaining(limit: -1, occupied: 0) == 0)
}

@Test func photoMenuMovesToFirstOrAdjacentIndex() {
    let a = UUID(), b = UUID(), c = UUID()
    let ids = [c, b, a]
    let first = PhotoStripLayout.move(.first, photo: a, in: ids)
    #expect(first?.from == 2)
    #expect(first?.to == 0)
    let earlier = PhotoStripLayout.move(.earlier, photo: a, in: ids)
    #expect(earlier?.from == 2)
    #expect(earlier?.to == 1)
    let later = PhotoStripLayout.move(.later, photo: b, in: ids)
    #expect(later?.from == 1)
    #expect(later?.to == 2)
}

@Test func photoMenuOmitsMovesAtEndsAndForMissingPhotos() {
    let first = UUID(), last = UUID()
    let ids = [first, last]
    #expect(PhotoStripLayout.move(.first, photo: first, in: ids) == nil)
    #expect(PhotoStripLayout.move(.earlier, photo: first, in: ids) == nil)
    #expect(PhotoStripLayout.move(.later, photo: last, in: ids) == nil)
    for action in PhotoStripLayout.Move.allCases {
        #expect(PhotoStripLayout.move(action, photo: last, in: [last]) == nil)
        #expect(PhotoStripLayout.move(action, photo: UUID(), in: ids) == nil)
    }
}
