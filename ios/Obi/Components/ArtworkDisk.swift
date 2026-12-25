// Account-scoped, regenerable artwork only. Store the original bytes once across URL aliases.
import CryptoKit
import Foundation
import ImageIO
import ObiNetwork

actor ArtworkDisk {
    private struct Entry: Codable {
        var digest: String
        var size: Int
        var saved: Date
        var used: Date
    }
    private let directory: URL
    private let limit: Int
    private var entries: [String: Entry] = [:]
    private var pinned = Set<String>()
    private var pending: [String: Task<Data?, Error>] = [:]
    private var retry: [String: Date] = [:]
    private var closed = false
    private var loaded = false

    init(account: String, root: URL = .cachesDirectory, limit: Int = 500 * 1024 * 1024) {
        directory = root.appending(path: "ObiArtwork").appending(path: Self.hash(Data(account.utf8)))
        self.limit = limit
    }

    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private var index: URL { directory.appending(path: "index.plist") }

    private func open() {
        guard !loaded else { return }
        loaded = true
        if let data = try? Data(contentsOf: index),
           let rows = try? PropertyListDecoder().decode([String: Entry].self, from: data) {
            entries = rows.filter { $0.value.digest.wholeMatch(of: /[a-f0-9]{64}/) != nil }
        }
    }

    func pin(_ sources: [String]) {
        pinned = Set(sources.map(Self.family))
    }

    private static func family(_ key: String) -> String {
        key.hasPrefix("https://coverartarchive.org/") ? key.replacing(/-((250)|(500)|(1200))$/, with: "") : key
    }

    private func variants(_ key: String) -> [String] {
        let base = Self.family(key)
        if base == key { return [key] }
        return [key] + [250,500,1200].filter { $0 > (Int(key.split(separator: "-").last ?? "") ?? 0) }
            .map { base + "-\($0)" } + [base]
    }

    func needsFetch(_ key: String) -> Bool {
        open()
        return !variants(key).contains { candidate in
            guard let row = entries[candidate],
                  key.hasPrefix("/api/cover/") || Date().timeIntervalSince(row.saved) < 30 * 86400 else { return false }
            return FileManager.default.fileExists(atPath: directory.appending(path: row.digest).path)
        }
    }

    /// 只看本机已有的图，不联网。
    func saved(_ key: String) -> Data? {
        open()
        for candidate in variants(key) {
            guard let row = entries[candidate], let data = try? Data(contentsOf: directory.appending(path: row.digest)),
                  data.count == row.size, Self.hash(data) == row.digest else { continue }
            return data
        }
        return nil
    }

    func bytes(_ key: String, fetch: @escaping @Sendable () async throws -> Data) async throws -> Data? {
        guard !closed else { return nil }
        open()
        for candidate in variants(key) {
            guard let row = entries[candidate],
                  let data = try? Data(contentsOf: directory.appending(path: row.digest), options: .mappedIfSafe),
                  data.count == row.size, Self.hash(data) == row.digest else { continue }
            entries[candidate]?.used = Date()
            if !key.hasPrefix("/api/cover/"), Date().timeIntervalSince(row.saved) > 30 * 86400 {
                Task { _ = try? await self.download(key, fetch: fetch) }
            }
            return data
        }
        return try await download(key, fetch: fetch)
    }

    private func download(_ key: String, fetch: @escaping @Sendable () async throws -> Data) async throws -> Data? {
        if closed || (retry[key] ?? .distantPast) > Date() { return nil }
        if let task = pending[key] { return try await task.value }
        let task = Task<Data?, Error> {
            let data = try await fetch()
            try Task.checkCancellation()
            guard !closed, let src = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetStatus(src) == .statusComplete, CGImageSourceGetCount(src) > 0
            else { throw APIError.invalidResponse }
            try? save(data, key: key)
            return data
        }
        pending[key] = task
        defer { pending[key] = nil }
        do { return try await task.value }
        catch {
            if case APIError.httpError(let reply) = error, reply.statusCode == 404 {
                retry[key] = Date().addingTimeInterval(86400)
            } else { retry[key] = Date().addingTimeInterval(60) }
            throw error
        }
    }

    private func save(_ data: Data, key: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let digest = Self.hash(data)
        let file = directory.appending(path: digest)
        if (try? Data(contentsOf: file)) != data { try data.write(to: file, options: .atomic) }
        var victims = Set<String>()
        if let old = entries[key] { victims.insert(old.digest) }
        entries[key] = Entry(digest: digest, size: data.count, saved: Date(), used: Date())
        var total = 0
        for (source, row) in entries.sorted(by: { $0.value.used > $1.value.used }) {
            if pinned.contains(Self.family(source)) { continue }
            total += row.size
            if total > limit { entries.removeValue(forKey: source); victims.insert(row.digest) }
        }
        try PropertyListEncoder().encode(entries).write(to: index, options: .atomic)
        for victim in victims.subtracting(entries.values.map(\.digest)) {
            try? FileManager.default.removeItem(at: directory.appending(path: victim))
        }
    }

    func retryMissing() { retry.removeAll() }

    func clear() {
        closed = true
        for task in pending.values { task.cancel() }
        entries.removeAll()
        try? FileManager.default.removeItem(at: directory)
    }
}
