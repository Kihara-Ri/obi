// 本机账本的封面与实物照片。封面按内容命名，照片整组切换。对照 storage.py 的 stash_cover、prepare_photos。
import CryptoKit
import Foundation
import ObiCore

struct LocalFiles {
    static let maxPhotos = 9
    let covers: URL
    let photos: URL
    private static let types = ["jpeg": "jpg", "png": "png", "webp": "webp"]

    init(directory: URL) {
        covers = directory.appending(path: "covers")
        photos = directory.appending(path: "photos")
    }

    static func decode(_ url: String) -> (ext: String, data: Data)? {
        guard url.hasPrefix("data:image/"), let mark = url.range(of: ";base64,") else { return nil }
        guard let ext = types[String(url[url.index(url.startIndex, offsetBy: 11)..<mark.lowerBound])],
              let data = Data(base64Encoded: String(url[mark.upperBound...])), !data.isEmpty else { return nil }
        return (ext, data)
    }

    /// 数据形式的封面落盘后换成引用，其余原样放行。
    func stash(_ cover: String) throws -> String {
        guard cover.hasPrefix("data:image/") else { return cover }
        try ensure(cover.utf8.count <= 3_000_000, "封面数据过大")
        guard let image = Self.decode(cover) else { throw LocalRuleError.invalid("封面数据损坏，请重新选择图片") }
        let digest = SHA256.hash(data: image.data).prefix(8).map { String(format: "%02x", $0) }.joined()
        let name = "\(digest).\(image.ext)"
        try write(image.data, to: covers.appending(path: name))
        return "/api/cover/" + name
    }

    func cover(_ name: String) -> Data? {
        guard name.matches(#"[0-9a-f]{16}\.(jpg|png|webp)"#) else { return nil }
        return try? Data(contentsOf: covers.appending(path: name))
    }

    /// 照片文件名带内容摘要，同一组照片的顺序记在账本里。
    func save(photo data: Data, ext: String) throws -> String {
        let name = SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined() + "." + ext
        try write(data, to: photos.appending(path: name))
        return name
    }

    func photo(_ name: String) -> Data? { try? Data(contentsOf: photos.appending(path: name)) }

    static func type(of name: String) -> String { "image/" + (name.hasSuffix("jpg") ? "jpeg" : String(name.suffix(name.hasSuffix("webp") ? 4 : 3))) }

    static func ext(of data: Data) -> String? {
        let head = [UInt8](data.prefix(12))
        if head.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        return head.count == 12 && head.starts(with: Array("RIFF".utf8)) && Array(head[8...]) == Array("WEBP".utf8) ? "webp" : nil
    }

    func write(_ data: Data, to file: URL) throws {
        if FileManager.default.fileExists(atPath: file.path) { return }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
