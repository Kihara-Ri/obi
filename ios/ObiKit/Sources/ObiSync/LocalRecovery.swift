// 草稿和待发队列共用账户磁盘 actor。恢复不触发网络请求。
import Foundation
import CryptoKit
import ObiNetwork

public extension LedgerModel {
    var hasUploads: Bool { pending.contains { $0.state == .waiting } && apiClient != nil && phase != .needsLogin }

    func undo(_ id: UUID) async throws {
        guard disk != nil, !isSigningOut else { throw APIError.requiresLogin }
        let title = pending.first { $0.id == id }?.summary ?? "操作"
        try await updateQueue { items in
            guard let index = items.firstIndex(where: { $0.id == id }), items[index].state == .waiting,
                  let deadline = items[index].undoUntil, deadline > Date() else {
                throw SyncFailure(message: "撤销时间已过，请核对同步结果")
            }
            items.remove(at: index)
        }
        releaseRecordMatch(id)
        lastWriteNotice = LedgerWriteNotice(summary: "已撤销 · " + title, path: "")
    }

    func loadDraft<T: Decodable & Sendable>(_ type: T.Type, key: String) async throws -> T? {
        guard let disk, !isSigningOut else { return nil }
        return try await disk.loadDraft(type, key: key)
    }

    func saveDraft<T: Encodable & Sendable>(_ value: T?, key: String) async throws {
        guard let disk, !isSigningOut else { throw APIError.requiresLogin }
        try await disk.saveDraft(value, key: key)
    }
}

extension LedgerDisk {
    private func draftURL(_ key: String) throws -> URL {
        guard !queueClosed else { throw APIError.requiresLogin }
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: "entry-drafts").appending(path: name)
    }

    func loadDraft<T: Decodable & Sendable>(_ type: T.Type, key: String) throws -> T? {
        let url = try draftURL(key)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    func saveDraft<T: Encodable & Sendable>(_ value: T?, key: String) throws {
        let url = try draftURL(key)
        let files = FileManager.default
        guard let value else {
            if files.fileExists(atPath: url.path) { try files.removeItem(at: url) }
            return
        }
        var folder = url.deletingLastPathComponent()
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        var settings = URLResourceValues()
        settings.isExcludedFromBackup = true
        try folder.setResourceValues(settings)
        try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
