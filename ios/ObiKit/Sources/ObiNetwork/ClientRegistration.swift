// 在 Obi 登记公用原生客户端和私有 scheme 回调。
import Foundation

/// 用动态注册取得供授权及后续会话复用的 client_id。
public struct ClientRegistration: Sendable {
    private let transport: HTTPTransport

    /// 创建注册客户端，可注入测试会话。
    public init(session: URLSession = .shared) {
        transport = HTTPTransport(session: session)
    }

    /// 登记可续期的公用原生客户端，返回服务器签发的 client_id。
    public func register(
        at server: DiscoveredServer, callbackScheme: String, clientName: String
    ) async throws -> String {
        let redirect = try Self.redirectURI(for: callbackScheme)
        var request = URLRequest(url: server.registrationEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(RegistrationRequest(
            redirect_uris: [redirect.absoluteString], client_name: clientName
        ))
        let response = try await transport.send(request)
        let data = try OAuthFailure.checked(response, success: 201)
        let registered = try decodeJSON(RegistrationResponse.self, from: data)
        guard !registered.client_id.isEmpty else { throw APIError.invalidResponse }
        return registered.client_id
    }

    static func redirectURI(for scheme: String) throws -> URL {
        let label = #"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"#
        let pattern = #"\A[a-z](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\."# + label + #")+\z"#
        guard scheme.utf8.count <= 253, scheme.range(of: pattern, options: .regularExpression) != nil,
              let url = URL(string: scheme + ":/oauth")
        else { throw OAuthError.invalidCallbackScheme }
        return url
    }

    private struct RegistrationRequest: Encodable {
        let application_type = "native"
        let token_endpoint_auth_method = "none"
        let grant_types = ["authorization_code", "refresh_token"]
        let redirect_uris: [String]
        let client_name: String
    }

    private struct RegistrationResponse: Decodable {
        let client_id: String
    }
}
