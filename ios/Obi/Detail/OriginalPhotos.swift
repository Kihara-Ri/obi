// 通过当前账本 Bearer 读取原图到临时目录，查看、存相册和分享共用一份，对照 web/src/core/photo-blobs.ts。
import Foundation
import ObiNetwork
import ObiSync

actor OriginalPhotos {
    nonisolated let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private var files: [ArtworkReference: URL] = [:]

    func fetch(_ reference: ArtworkReference, using client: APIClient) async throws -> URL {
        if let file = files[reference] { return file }
        guard let request = reference.request else { throw APIError.invalidAPIPath }
        let reply = try await client.get(request.path, query: request.query)
        try Task.checkCancellation()
        let ext = switch reply.header("Content-Type")?.split(separator: ";").first {
        case "image/jpeg": "jpg"
        case "image/png": "png"
        case "image/webp": "webp"
        default: ""
        }
        guard !ext.isEmpty, !reply.body.isEmpty else { throw APIError.invalidResponse }
        let index: Int, version: Int
        if case .photo(_, let position, let revision) = reference { (index, version) = (position + 1, revision) } else { (index, version) = (1, 0) }
        let folder = folder.appending(path: "\(version)")
        let file = folder.appending(path: "实物照片 \(index).\(ext)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try reply.body.write(to: file, options: [.atomic, .completeFileProtection])
        files[reference] = file
        return file
    }

    deinit { try? FileManager.default.removeItem(at: folder) }
}
