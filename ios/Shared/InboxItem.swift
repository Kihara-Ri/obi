// 仅共享扩展自己的钥匙串组。主程序显式指定该组，授权令牌仍在主程序默认组。
import Foundation
import Security

struct InboxItem: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let text: String
    let date: Date

    init?(_ raw: String, now: Date = .now) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.count <= 2048 else { return nil }
        id = UUID()
        text = value
        date = now
    }

    enum Failure: LocalizedError {
        case unavailable, full
        var errorDescription: String? {
            switch self {
            case .unavailable: "无法访问本机收件箱，请解锁手机后重试。"
            case .full: "收件箱已满，请先在 Obi 中清理。"
            }
        }
    }

    private static func query(_ id: UUID? = nil) throws -> [String: Any] {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "ObiInbox") as? String, !group.isEmpty else {
            throw Failure.unavailable
        }
        var result: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Obi.Share.Inbox.v1",
            kSecAttrAccessGroup as String: group
        ]
        if let id { result[kSecAttrAccount as String] = id.uuidString }
        return result
    }

    static func read() throws -> [InboxItem] {
        var query = try query()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var raw: CFTypeRef?
        let code = SecItemCopyMatching(query as CFDictionary, &raw)
        if code == errSecItemNotFound { return [] }
        guard code == errSecSuccess, let rows = raw as? [Data] else { throw Failure.unavailable }
        let items = try rows.map { try JSONDecoder().decode(Self.self, from: $0) }
        return items.sorted { $0.date > $1.date }
    }

    func save() throws {
        let items = try Self.read()
        if items.contains(where: { $0.text == text }) { return }
        guard items.count < 30 else { throw Failure.full }
        var query = try Self.query(id)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        query[kSecValueData as String] = try JSONEncoder().encode(self)
        guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else { throw Failure.unavailable }
    }

    func delete() throws {
        let status = SecItemDelete(try Self.query(id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.unavailable }
    }
}
