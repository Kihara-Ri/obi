// 对照 web/src/core/photos.ts，压缩实物照片并通过新像素图去除原图元数据。
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 照片压缩失败。
public enum PhotoEncodingError: LocalizedError, Equatable, Sendable {
    /// 无法读取或生成图像。
    case decodeFailed
    /// 单张 JPEG 超过服务端允许大小。
    case tooLarge

    /// 对应网页的照片错误提示。
    public var errorDescription: String? {
        switch self {
        case .decodeFailed: "图片解码失败"
        case .tooLarge: "单张照片过大，请重拍或压缩后再上传"
        }
    }
}

/// 将 ImageIO 可读的图像转为录入用 JPEG。
public enum PhotoEncoder {
    /// 应用 EXIF 方向，以白底合成，长边至多 1600 像素。
    public static func encode(_ data: Data) throws -> Data {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600,
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              let context = CGContext(data: nil, width: thumbnail.width, height: thumbnail.height,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw PhotoEncodingError.decodeFailed }
        let bounds = CGRect(x: 0, y: 0, width: thumbnail.width, height: thumbnail.height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)
        context.draw(thumbnail, in: bounds)
        let output = NSMutableData()
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw PhotoEncodingError.decodeFailed }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PhotoEncodingError.decodeFailed }
        guard output.length <= 8 * 1024 * 1024 else { throw PhotoEncodingError.tooLarge }
        return output as Data
    }
}

/// 表单里的一个实物照片槽。
public struct EntryPhoto: Codable, Equatable, Identifiable, Sendable {
    /// 压缩状态。
    public enum State: Codable, Equatable, Sendable {
        /// 占位等待压缩。
        case processing
        /// 已保存在服务器上的照片索引。
        case existing(Int)
        /// 压缩完的 JPEG 字节。
        case ready(Data)
        /// 可显示的失败说明。
        case failed(String)
    }

    /// 在移除和换位时保持不变的标识。
    public let id: UUID
    /// 当前照片状态。
    public internal(set) var state: State

    /// 创建照片槽。
    public init(id: UUID = UUID(), state: State) {
        self.id = id
        self.state = state
    }
}
