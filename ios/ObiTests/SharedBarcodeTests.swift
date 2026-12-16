// 使用固定样本库的 EAN-13，覆盖系统图片对象与文件两条路径。
import Testing
import UIKit
@testable import Obi

@MainActor @Test func shareBarcodeUsesPixels() throws {
    let image = sampleBarcode()
    let pixels = try #require(image.cgImage)
    let file = try #require(image.pngData())
    #expect(SharedBarcode.decode(pixels) == "2001000000012")
    #expect(SharedBarcode.decode(file) == "2001000000012")
    #expect(SharedBarcode.decode(Data()) == nil)
}

// tools.seed_samples.barcode_confirmation_sample() 的固定条码，首位 2 的左半编码为 LLGGLG。
@MainActor private func sampleBarcode() -> UIImage {
    let codes = ["0001101", "0011001", "0010011", "0111101", "0100011",
                 "0110001", "0101111", "0111011", "0110111", "0001011"]
    let digits = "2001000000012".compactMap(\.wholeNumberValue)
    func invert(_ code: String) -> String { String(code.map { $0 == "0" ? "1" : "0" }) }
    var bits = "101"
    for (i, parity) in "LLGGLG".enumerated() {
        let code = codes[digits[i + 1]]
        bits += parity == "L" ? code : String(invert(code).reversed())
    }
    bits += "01010"
    for digit in digits.suffix(6) { bits += invert(codes[digit]) }
    bits += "101"
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: CGSize(width: 1000, height: 650), format: format).image { ctx in
        UIColor.white.setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: 1000, height: 650))
        UIColor.black.setFill()
        for (i, bit) in bits.enumerated() where bit == "1" {
            ctx.fill(CGRect(x: 120 + i * 8, y: 85, width: 8, height: 480))
        }
    }
}
