// 用程序生成 PNG 与带 EXIF 方向的 JPEG，测试实物照片压缩边界。
import CoreGraphics
import Foundation
import ImageIO
import ObiEntry
import Testing
import UniformTypeIdentifiers

func makeImage(width: Int, height: Int, type: UTType, properties: [CFString: Any] = [:]) throws -> Data {
    let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                         bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let data = NSMutableData()
    let output = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(output, try #require(context.makeImage()), properties as CFDictionary)
    try #require(CGImageDestinationFinalize(output))
    return data as Data
}

@Test func photoEncoderDownsizesAndCompositesTransparentPNGOnWhite() throws {
    let input = try makeImage(width: 2400, height: 1200, type: .png)
    let jpeg = try PhotoEncoder.encode(input)
    let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
    #expect(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(image.width == 1600 && image.height == 800)
    let pixel = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                       space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    pixel.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    let rgb = try #require(pixel.data).assumingMemoryBound(to: UInt8.self)
    #expect(rgb[0] >= 250 && rgb[1] >= 250 && rgb[2] >= 250)
}

@Test func photoEncoderAppliesEXIFOrientationAndStripsGPS() throws {
    let input = try makeImage(width: 60, height: 30, type: .jpeg, properties: [
        kCGImagePropertyOrientation: 6,
        kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 10, kCGImagePropertyGPSLatitudeRef: "N",
                                        kCGImagePropertyGPSLongitude: 20, kCGImagePropertyGPSLongitudeRef: "E"],
    ])
    let before = try #require(CGImageSourceCreateWithData(input as CFData, nil))
    let original = try #require(CGImageSourceCopyPropertiesAtIndex(before, 0, nil) as? [String: Any])
    #expect(original[kCGImagePropertyGPSDictionary as String] != nil)
    let jpeg = try PhotoEncoder.encode(input)
    let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(image.width == 30 && image.height == 60)
    let metadata = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
    #expect(metadata[kCGImagePropertyGPSDictionary as String] == nil)
    #expect(metadata[kCGImagePropertyOrientation as String] as? Int != 6)
}

@Test func photoEncoderDecodingError() {
    #expect(throws: PhotoEncodingError.decodeFailed) { try PhotoEncoder.encode(Data([0, 1, 2])) }
}
