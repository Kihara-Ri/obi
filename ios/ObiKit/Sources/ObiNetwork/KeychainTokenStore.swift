// 每个服务器只用一项 Keychain 通用密码存储完整凭据。
import Foundation
import Security

/// Keychain 操作失败或已有记录无法读取。
public enum TokenStoreError: LocalizedError, Equatable, Sendable {
    /// 原始 Security 状态码。
    case keychain(OSStatus)
    /// Keychain 中的记录格式无效。
    case invalidRecord

    /// 返回凭据存储错误说明。
    public var errorDescription: String? {
        switch self {
        case .keychain(let status): "无法访问钥匙串（\(status)）"
        case .invalidRecord: "已保存的登录信息格式无效"
        }
    }
}

/// 用系统数据保护 Keychain 保存令牌，使用设备首次解锁后可访问的条目。
public struct KeychainTokenStore: TokenStore {
    private let service: String

    /// 创建令牌存储，service 可用于区分 App 的测试环境。
    public init(service: String = "ObiNetwork.OAuth") {
        self.service = service
    }

    /// 读取指定服务器的完整凭据。
    public func load(for origin: URL) throws -> OAuthTokens? {
        var search = query(for: origin)
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw TokenStoreError.keychain(status) }
        guard let data = item as? Data,
              let tokens = try? JSONDecoder().decode(OAuthTokens.self, from: data)
        else { throw TokenStoreError.invalidRecord }
        return tokens
    }

    /// 将令牌对、过期时间与注册 ID 作为一个 ValueData 整体替换。
    public func save(_ tokens: OAuthTokens, for origin: URL) throws {
        let search = query(for: origin)
        let data = try JSONEncoder().encode(tokens)
        let update = [kSecValueData as String: data]
        var status = SecItemUpdate(search as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = search
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
            if status == errSecDuplicateItem {
                status = SecItemUpdate(search as CFDictionary, update as CFDictionary)
            }
        }
        guard status == errSecSuccess else { throw TokenStoreError.keychain(status) }
    }

    /// 删除指定服务器对应的 Keychain 条目。
    public func delete(for origin: URL) throws {
        let status = SecItemDelete(query(for: origin) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw TokenStoreError.keychain(status)
        }
    }

    private func query(for origin: URL) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: origin.absoluteString,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }
}
