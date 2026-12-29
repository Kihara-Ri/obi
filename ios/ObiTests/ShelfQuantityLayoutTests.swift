// Render the actual inventory row to guard the price column against quantity-label displacement.
import SwiftUI
import UIKit
import Testing
@testable import Obi

@MainActor @Test func stockQuantityPreservesRowGeometry() throws {
    let record = try testRecord(#"{"id":"demo","title":"Sample Album","artist":"Sample Artist","status":"overseas","currency":"JPY","price":"2575","cost":"107.40","revision":1,"label":"DEMO-01","obi":"无侧标","version":"Jewel Case","releaseInfo":{"country":"United States","pendingRelease":"1"}}"#)
    for width: CGFloat in [320, 370] {
        func render(_ quantity: Int) throws -> CGImage {
            let renderer = ImageRenderer(content:
                ShelfAlbumRow(record: record, covers: nil, lastSynced: nil, acquisition: true, quantity: quantity)
                    .frame(width: width).padding(.vertical, 4).background(.white)
                    .environment(\.colorScheme, .light)
                    .environment(\.dynamicTypeSize, .large))
            renderer.scale = 2
            return try #require(renderer.cgImage)
        }
        func trailingInk(_ image: CGImage) throws -> Int {
            let w = image.width, h = image.height
            var pixels = [UInt8](repeating: 255, count: w * h * 4)
            return try pixels.withUnsafeMutableBytes { raw in
                let context = try #require(CGContext(data: raw.baseAddress, width: w, height: h,
                    bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                for x in stride(from: w - 1, through: w * 2 / 3, by: -1) {
                    for y in 0..<h {
                        let i = (y * w + x) * 4
                        if raw[i] < 170 && raw[i + 1] < 170 && raw[i + 2] < 170 && raw[i + 3] > 190 { return x }
                    }
                }
                return 0
            }
        }
        let ordinary = try render(1), grouped = try render(2)
        #expect(ordinary.height == grouped.height, "Quantity must not change the row height")
        // Cover is fixed to WebMetric.cover; the entire title/artist/facts/price zone
        // must stay pixel-identical when the count appears, in both axes.
        func textZone(_ image: CGImage) throws -> Data {
            let x = Int((WebMetric.cover + 8) * 2)
            let region = try #require(image.cropping(to: CGRect(x: x, y: 0, width: image.width - x, height: image.height)))
            return try #require(UIImage(cgImage: region).pngData())
        }
        #expect(try textZone(ordinary) == textZone(grouped), "Quantity must not move or modify the text area")
        let a = try trailingInk(ordinary), b = try trailingInk(grouped)
        #expect(a > ordinary.width - 16, "Ordinary price must be at the right edge")
        #expect(abs(a - b) <= 1, "Quantity must not displace price: width \(width), \(a) versus \(b)")
    }
}
