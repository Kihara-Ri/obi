// 组装一次 OAuth 浏览器授权，验证回调并兑换令牌。
import Foundation

/// 由 App 层在主线程提供系统浏览器审批。
public protocol WebAuthenticating: Sendable {
    /// 打开审批 URL，等待指定私有 scheme 的回调。
    @MainActor func authenticate(url: URL, callbackScheme: String) async throws -> URL
}

/// 一次授权尝试的 state、PKCE 和回调验证。同一个授权码只交换一次。
public struct AuthorizationSession: Sendable {
    /// 交给系统浏览器的审批 URL。
    public let authorizationURL: URL
    /// 交给系统浏览器的私有回调 scheme。
    public let callbackScheme: String

    private let server: DiscoveredServer
    private let clientID: String
    private let redirectURI: URL
    private let state: String
    private let verifier: String

    /// 用已登记的 client_id 和回调 scheme 创建新的独立授权请求。
    public init(server: DiscoveredServer, clientID: String, callbackScheme: String) throws {
        self.server = server
        self.clientID = clientID
        self.callbackScheme = callbackScheme
        redirectURI = try ClientRegistration.redirectURI(for: callbackScheme)
        state = try PKCE.generateVerifier()
        verifier = try PKCE.generateVerifier()

        var parts = URLComponents(url: server.authorizationEndpoint, resolvingAgainstBaseURL: false)
        parts?.percentEncodedQuery = encodedParameters([
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: redirectURI.absoluteString),
            .init(name: "scope", value: "app:ledger"),
            .init(name: "state", value: state),
            .init(name: "code_challenge", value: PKCE.challenge(for: verifier)),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "resource", value: server.resource.absoluteString),
        ])
        guard let url = parts?.url else { throw APIError.invalidMetadata }
        authorizationURL = url
    }

    /// 验证登记回调地址、state 与 iss，再返回授权码或审批错误。
    public func authorizationCode(from callback: URL) throws -> String {
        guard var parts = URLComponents(url: callback, resolvingAgainstBaseURL: false),
              parts.fragment == nil, let query = parts.percentEncodedQuery
        else { throw OAuthError.invalidCallback }
        parts.query = nil
        guard parts.url?.absoluteString == redirectURI.absoluteString else { throw OAuthError.invalidCallback }
        parts.percentEncodedQuery = query.replacingOccurrences(of: "+", with: "%20")

        var parameters: [String: String] = [:]
        for item in parts.queryItems ?? [] {
            guard parameters.updateValue(item.value ?? "", forKey: item.name) == nil else {
                throw OAuthError.invalidCallback
            }
        }
        guard parameters["state"] == state else { throw OAuthError.stateMismatch }
        guard parameters["iss"] == server.origin.absoluteString else { throw OAuthError.issuerMismatch }
        if let error = parameters["error"] {
            guard !error.isEmpty, parameters["code"] == nil else { throw OAuthError.invalidCallback }
            if error == "access_denied" { throw OAuthError.accessDenied }
            throw OAuthError.server(code: error, description: parameters["error_description"])
        }
        guard let code = parameters["code"], !code.isEmpty else { throw OAuthError.missingCode }
        return code
    }

    /// 验证回调并以原始 verifier 换取令牌，调用方保存完整令牌对。
    public func exchange(callback: URL, session: URLSession = .shared) async throws -> OAuthTokens {
        let code = try authorizationCode(from: callback)
        return try await OAuthTokenRequest(server: server, transport: HTTPTransport(session: session)).send(
            clientID: clientID, fields: [
                .init(name: "grant_type", value: "authorization_code"),
                .init(name: "code", value: code),
                .init(name: "redirect_uri", value: redirectURI.absoluteString),
                .init(name: "code_verifier", value: verifier),
            ], clock: { Date() }
        )
    }
}
