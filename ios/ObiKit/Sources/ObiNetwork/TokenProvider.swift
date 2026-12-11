// 串行轮换单个服务器的令牌，并等待完整凭据保存后再放行调用。
import Foundation

/// 为一个服务器会话提供有效令牌。同一 origin 的调用共用一个 provider。
public actor TokenProvider {
    nonisolated let origin: URL
    private let store: any TokenStore
    private let request: OAuthTokenRequest
    private let clock: @Sendable () -> Date
    private var renewal: Task<String, Error>?
    private var pendingSave: OAuthTokens?
    private var pendingDeletion = false
    private var suspended = false

    /// 绑定发现结果和令牌存储。完成重新授权后可用已保存的新记录创建新的 provider。
    public init(
        server: DiscoveredServer, store: any TokenStore,
        session: URLSession = .shared, clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        origin = server.origin
        self.store = store
        request = OAuthTokenRequest(server: server, transport: HTTPTransport(session: session))
        self.clock = clock
    }

    /// 读取有效的 access token，必要时续期。授权失效时抛出 requiresLogin。
    public func accessToken() async throws -> String {
        try await accessToken(rejectedToken: nil)
    }

    func accessToken(rejectedToken: String?) async throws -> String {
        try checkActive()
        if let renewal { return try await activeResult(renewal) }
        if pendingDeletion { try requireLogin() }
        if let pendingSave {
            try store.save(pendingSave, for: origin)
            self.pendingSave = nil
        }
        guard let tokens = try store.load(for: origin) else { throw APIError.requiresLogin }
        if tokens.expiresAt > clock(), tokens.accessToken != rejectedToken {
            return tokens.accessToken
        }

        guard let refreshToken = tokens.refreshToken else { try requireLogin() }
        let task = Task { try await renew(refreshToken, clientID: tokens.clientID) }
        renewal = task
        return try await activeResult(task)
    }

    func suspend() async {
        suspended = true
        // 轮换可能已在服务器提交，等旧凭据写入结束后才能替换或清除。
        _ = await renewal?.result
    }

    func resume() { suspended = false }

    private func activeResult(_ task: Task<String, Error>) async throws -> String {
        let result = await task.result
        try checkActive()
        return try result.get()
    }

    private func checkActive() throws {
        try Task.checkCancellation()
        if suspended { throw CancellationError() }
    }

    private func renew(_ refreshToken: String, clientID: String) async throws -> String {
        defer { renewal = nil }
        let tokens: OAuthTokens
        do {
            tokens = try await request.send(clientID: clientID, fields: [
                .init(name: "grant_type", value: "refresh_token"),
                .init(name: "refresh_token", value: refreshToken),
            ], clock: clock)
        } catch OAuthError.server(code: "invalid_grant", description: _) {
            try requireLogin()
        }

        // 服务器已消耗旧续期令牌。写盘失败后只重试保存，重发旧令牌会撤销整组授权。
        pendingSave = tokens
        try store.save(tokens, for: origin)
        pendingSave = nil
        return tokens.accessToken
    }

    private func requireLogin() throws -> Never {
        pendingDeletion = true
        try store.delete(for: origin)
        pendingDeletion = false
        throw APIError.requiresLogin
    }
}
