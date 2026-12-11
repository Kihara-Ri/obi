// 以服务器 origin 为键读写完整的 OAuth 凭据记录。
import Foundation
import Synchronization

/// 线程安全的令牌存储。每次持久化都整体替换同一 origin 的记录。
public protocol TokenStore: Sendable {
    /// 读取完整记录，尚未保存时返回 nil。
    func load(for origin: URL) throws -> OAuthTokens?
    /// 设置同一 origin 的完整凭据记录。
    func save(_ tokens: OAuthTokens, for origin: URL) throws
    /// 删除指定 origin 的凭据，允许重复删除。
    func delete(for origin: URL) throws
}

/// 供测试或临时会话使用的线程安全内存令牌存储。
public final class InMemoryTokenStore: TokenStore {
    private let records = Mutex<[String: OAuthTokens]>([:])

    /// 创建没有凭据的内存存储。
    public init() {}

    /// 读取指定服务器的凭据。
    public func load(for origin: URL) -> OAuthTokens? {
        records.withLock { $0[origin.absoluteString] }
    }

    /// 整体替换指定服务器的凭据。
    public func save(_ tokens: OAuthTokens, for origin: URL) {
        records.withLock { $0[origin.absoluteString] = tokens }
    }

    /// 清除指定服务器的凭据。
    public func delete(for origin: URL) {
        records.withLock { $0[origin.absoluteString] = nil }
    }
}
