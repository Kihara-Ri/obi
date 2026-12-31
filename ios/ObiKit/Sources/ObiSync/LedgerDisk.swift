// 在独立 actor 中管理账户文件、快照和原子更新的待发队列。
import Foundation
import ObiCore
import ObiNetwork

struct StoredLedger: Sendable {
    let account: AccountInfo
    /// 本机账本为 nil。
    let server: DiscoveredServer?
    let snapshot: LedgerSnapshot
    let lastSynced: Date?
    let pending: [PendingOperation]
    let outboxFailure: String?
    let requiresFullPull: Bool
    /// 手机上还有离线账本没有并入服务器。
    var needsMerge = false
}

struct ClientRegistrationRecord: Codable {
    let origin: URL
    let callbackScheme: String
    let clientID: String
}

actor LedgerDisk {
    struct QueueUpdate: Sendable {
        let items: [PendingOperation]
        let revision: Int
    }

    let directory: URL
    private var pending: [PendingOperation] = []
    private var revision = 0
    private var outboxFailure: String?
    var queueClosed = false
    private var unreadableOutbox = false

    init(directory: URL) {
        self.directory = directory
    }

    func open() throws -> StoredLedger? {
        guard let account = try read(AccountInfo.self, "account.json") else { return nil }
        let server = account.isLocal ? nil : try read(DiscoveredServer.self, "server.json")
        guard try account.isLocal || server?.isValid(for: account.origin) == true else { throw APIError.invalidMetadata }

        let snapshot: LedgerSnapshot?
        do {
            snapshot = try read(LedgerSnapshot.self, "snapshot.json")
        } catch is DecodingError {
            try remove("snapshot.json")
            snapshot = nil
        }
        let savedAt = snapshot.flatMap { _ in
            try? directory.appending(path: "snapshot.json").resourceValues(
                forKeys: [.contentModificationDateKey]
            ).contentModificationDate
        }

        pending = []
        outboxFailure = nil
        unreadableOutbox = false
        do {
            pending = try read([PendingOperation].self, "outbox.json") ?? []
            try QuarantinedOutbox.validate(pending)
            prepare(pending)
            if let archive = try QuarantinedOutbox.archives(in: directory).sorted().last {
                outboxFailure = "待发队列已损坏，原文件保留为 \(archive)"
            }
        } catch is DecodingError {
            pending = []
            do {
                let archive = try QuarantinedOutbox.archiveActiveQueue(in: directory)
                outboxFailure = "待发队列已损坏，原文件保留为 \(archive)"
            } catch {
                unreadableOutbox = true
                outboxFailure = "待发队列已损坏，原文件仍保留在 outbox.json，无法归档"
            }
        } catch {
            unreadableOutbox = true
            outboxFailure = "无法读取待发队列：\(error.localizedDescription)"
        }
        let fullPullMarker = directory.appending(path: "full-sync.json")
        return StoredLedger(account: account, server: server, snapshot: snapshot ?? LedgerSnapshot(),
                            lastSynced: savedAt, pending: pending, outboxFailure: outboxFailure,
                            requiresFullPull: FileManager.default.fileExists(atPath: fullPullMarker.path),
                            needsMerge: !account.isLocal && hasLocalLedger)
    }

    func registration(for origin: URL, scheme: String) -> String? {
        let entry = try? read(ClientRegistrationRecord.self, "registration.json")
        guard let entry, entry.origin == origin, entry.callbackScheme == scheme else { return nil }
        return entry.clientID
    }

    func saveRegistration(_ entry: ClientRegistrationRecord) throws {
        try write(entry, "registration.json")
    }

    func saveAccount(_ account: AccountInfo, server: DiscoveredServer,
                     tokens: OAuthTokens, store: any TokenStore) throws {
        let previous = try store.load(for: account.origin)
        try store.save(tokens, for: account.origin)
        do {
            try write(server, "server.json")
            try write(account, "account.json")
            queueClosed = false
        } catch let writeError {
            if let previous {
                try store.save(previous, for: account.origin)
            } else {
                try store.delete(for: account.origin)
            }
            throw writeError
        }
    }

    func credentials(for origin: URL, store: any TokenStore) throws -> OAuthTokens? {
        try store.load(for: origin)
    }

    func clearAccount(_ account: AccountInfo, store: any TokenStore) throws {
        queueClosed = true
        try store.delete(for: account.origin)
        if unreadableOutbox {
            _ = try QuarantinedOutbox.archiveActiveQueue(in: directory)
            unreadableOutbox = false
        }
        try QuarantinedOutbox.retainAfterSignOut(in: directory)
        for name in ["entry-drafts", "outbox.json", "snapshot.json", "full-sync.json", "account.json", "server.json",
                     Self.localName, Self.copyName] {
            try remove(name)
        }
        pending = []
        outboxFailure = nil
    }

    func firstWaiting() -> PendingOperation? {
        pending.first { $0.state == .waiting }
    }

    func editQueue(_ edit: @Sendable (inout [PendingOperation]) throws -> Void) throws -> QueueUpdate {
        guard !queueClosed else { throw APIError.requiresLogin }
        if let outboxFailure { throw SyncFailure(message: outboxFailure) }
        var updated = pending
        try edit(&updated)
        prepare(updated)
        if updated != pending {
            try write(updated, "outbox.json")
            pending = updated
            revision += 1
        }
        return QueueUpdate(items: pending, revision: revision)
    }

    /// 在磁盘 actor 上解析正文，界面读 `fields` 时已经有结果。
    private func prepare(_ items: [PendingOperation]) { for item in items { _ = item.fields } }

    func requireFullPull() throws {
        try write(true, "full-sync.json")
    }

    func applying(_ data: Data, to snapshot: LedgerSnapshot, full: Bool) throws -> LedgerSnapshot {
        let changes = try SyncChanges(data: data)
        guard !changes.cursor.isEmpty, !full || changes.reset else { throw APIError.invalidResponse }
        var updated = snapshot
        try updated.apply(changes)
        return updated
    }

    func saveSnapshot(_ snapshot: LedgerSnapshot, full: Bool) throws {
        try write(snapshot, "snapshot.json")
        if full { try remove("full-sync.json") }
    }

    func read<Value: Decodable>(_ type: Value.Type, _ name: String) throws -> Value? {
        do {
            let data = try Data(contentsOf: directory.appending(path: name))
            return try JSONDecoder().decode(type, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    func write<Value: Encodable>(_ value: Value, _ name: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(
            to: directory.appending(path: name),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }

    func remove(_ name: String) throws {
        do {
            try FileManager.default.removeItem(at: directory.appending(path: name))
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // 重试清理或首次无缓存时，文件可能已不存在。
        }
    }
}
