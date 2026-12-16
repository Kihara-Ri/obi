// 将分享的编码图片或系统图片对象转为有像素尺寸的图，再交给 Vision。
import ImageIO
import Foundation
import Vision

enum SharedBarcode {
    static func decode(_ data: Data) -> String? {
        guard !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2048
              ] as CFDictionary) else { return nil }
        return decode(image)
    }

    static func decode(_ image: CGImage) -> String? {
        let primary = VNDetectBarcodesRequest()
        do {
            return try uniqueCode(in: image, using: primary)
        } catch {
            // 某些运行环境无法创建推理上下文。只在执行失败时回退，不重试多码结果。
            guard let revision = VNDetectBarcodesRequest.supportedRevisions.first,
                  revision < primary.revision else { return nil }
            let fallback = VNDetectBarcodesRequest()
            fallback.revision = revision
            return try? uniqueCode(in: image, using: fallback)
        }
    }

    private static func uniqueCode(in image: CGImage, using request: VNDetectBarcodesRequest) throws -> String? {
        request.symbologies = [.ean8, .ean13, .upce, .itf14]
        try VNImageRequestHandler(cgImage: image).perform([request])
        let codes = Set(request.results?.compactMap(\.payloadStringValue) ?? [])
        return codes.count == 1 ? codes.first : nil
    }
}
