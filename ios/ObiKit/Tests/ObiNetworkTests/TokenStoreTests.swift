// 覆盖内存和 Keychain 的完整凭据更新、实例隔离及重复删除。
import Foundation
import Security
import Testing
@testable import ObiNetwork

@Test func inMemoryStoreReplacesAndIsolatesRecords() throws {
    try checkStore(InMemoryTokenStore())
}

@Test(.enabled(if: try keychainIsAvailable(), "当前 macOS 进程无法访问数据保护 Keychain"))
func keychainStoreReplacesAndIsolatesRecords() throws {
    try checkStore(KeychainTokenStore(service: "ObiNetwork.Test." + UUID().uuidString))
}

private func keychainIsAvailable() throws -> Bool {
    let store = KeychainTokenStore(service: "ObiNetwork.Test." + UUID().uuidString)
    let origin = try ServerDiscovery.normalize("https://probe.example.test")
    do {
        try store.save(savedTokens(), for: origin)
        try store.delete(for: origin)
        return true
    } catch TokenStoreError.keychain(let status) {
        #if os(macOS)
        if [errSecMissingEntitlement, errSecNotAvailable, errSecInteractionNotAllowed, errSecAuthFailed].contains(status) {
            return false
        }
        #endif
        throw TokenStoreError.keychain(status)
    }
}

private func checkStore(_ store: any TokenStore) throws {
    let a = try ServerDiscovery.normalize("https://a.example.test")
    let b = try ServerDiscovery.normalize("https://a.example.test:8443")
    defer {
        do {
            try store.delete(for: a)
            try store.delete(for: b)
        } catch {
            Issue.record("无法清理测试凭据：\(error)")
        }
    }
    let first = savedTokens()
    let second = OAuthTokens(accessToken: "once", refreshToken: nil, expiresAt: testTime, clientID: "another-client")
    #expect(try store.load(for: a) == nil)
    try store.save(first, for: a)
    try store.save(second, for: b)
    #expect(try store.load(for: a) == first)
    #expect(try store.load(for: b) == second)
    try store.save(second, for: a)
    #expect(try store.load(for: a) == second)
    try store.delete(for: a)
    try store.delete(for: a)
    #expect(try store.load(for: a) == nil)
    #expect(try store.load(for: b) == second)
}
