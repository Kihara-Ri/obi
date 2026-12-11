// OAuth 令牌对及两种授权流程共用的 token endpoint 表单。
import Foundation

/// 同一授权的访问凭据、可选续期凭据、到期时间及注册 ID。
public struct OAuthTokens: Codable, Equatable, Sendable {
    /// 用作 Authorization Bearer 的访问令牌。
    public let accessToken: String
    /// 用于续期的最新令牌。「仅这一次」授权没有此值。
    public let refreshToken: String?
    /// 访问令牌的本地到期时间。
    public let expiresAt: Date
    /// 该令牌所属的公用客户端注册 ID。
    public let clientID: String

    /// 创建完整的凭据记录。
    public init(accessToken: String, refreshToken: String?, expiresAt: Date, clientID: String) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.clientID = clientID
    }
}

struct OAuthTokenRequest: Sendable {
    let server: DiscoveredServer
    let transport: HTTPTransport

    func send(
        clientID: String, fields: [URLQueryItem], clock: @Sendable () -> Date
    ) async throws -> OAuthTokens {
        var request = URLRequest(url: server.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(encodedParameters(fields + [
            .init(name: "client_id", value: clientID),
            .init(name: "resource", value: server.resource.absoluteString),
        ], form: true).utf8)

        // 请求开始时计时，避免把网络往返耗时计入令牌的有效期。
        let issuedAfter = clock()
        let response = try await transport.send(request)
        let data = try OAuthFailure.checked(response, success: 200)
        let token = try decodeJSON(TokenResponse.self, from: data)
        guard token.token_type.lowercased() == "bearer", !token.access_token.isEmpty,
              token.refresh_token != "", token.expires_in > 0
        else { throw APIError.invalidResponse }
        return OAuthTokens(
            accessToken: token.access_token, refreshToken: token.refresh_token,
            expiresAt: issuedAfter.addingTimeInterval(TimeInterval(token.expires_in)), clientID: clientID
        )
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Int
        let token_type: String
    }
}
