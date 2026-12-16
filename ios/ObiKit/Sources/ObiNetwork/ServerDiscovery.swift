// 校验服务器原生 API 级别并读取同源 OAuth 元数据。
import Foundation

/// 通过发现校验的 Obi 实例和应用授权端点。
public struct DiscoveredServer: Codable, Equatable, Sendable {
    /// 服务器根地址，同时用于比较 OAuth issuer 和划分凭据。
    public let origin: URL
    /// 服务器声明的原生接口级别。
    public let apiLevel: Int
    /// OAuth 应用资源地址。
    public let resource: URL
    /// 授权申请入口。
    public let authorizationEndpoint: URL
    /// 授权码兑换和令牌续期入口。
    public let tokenEndpoint: URL
    /// 动态客户端注册入口。
    public let registrationEndpoint: URL
    /// 令牌撤销入口。
    public let revocationEndpoint: URL
}

/// 发现支持原生账本访问的 Obi 服务器。
public struct ServerDiscovery: Sendable {
    private let transport: HTTPTransport

    /// 创建发现客户端，可注入测试会话。
    public init(session: URLSession = .shared) {
        transport = HTTPTransport(session: session)
    }

    /// 校验根地址并读取健康信息、资源元数据和授权服务器元数据。
    public func discover(_ address: String) async throws -> DiscoveredServer {
        let origin = try Self.normalize(address)
        let health: Health = try await fetch(origin, path: "api/health")
        guard let level = health.apiLevel, level >= 1 else {
            throw APIError.unsupportedAPILevel(found: health.apiLevel)
        }

        let app: ResourceMetadata = try await fetch(origin, path: ".well-known/oauth-protected-resource/api")
        let resource = origin.appending(path: "api")
        let issuer = origin.absoluteString
        guard app.resource == resource.absoluteString, app.authorization_servers.contains(issuer) else {
            throw APIError.invalidMetadata
        }

        let metadata: AuthorizationMetadata = try await fetch(origin, path: ".well-known/oauth-authorization-server")
        guard metadata.issuer == issuer else { throw APIError.invalidMetadata }
        return try DiscoveredServer(
            origin: origin, apiLevel: level, resource: resource,
            authorizationEndpoint: Self.endpoint(metadata.authorization_endpoint, on: origin),
            tokenEndpoint: Self.endpoint(metadata.token_endpoint, on: origin),
            registrationEndpoint: Self.endpoint(metadata.registration_endpoint, on: origin),
            revocationEndpoint: Self.endpoint(metadata.revocation_endpoint, on: origin)
        )
    }

    /// 裸域名默认使用 HTTPS，去掉根路径的尾斜杠。HTTP 仅接受 localhost 和 127.0.0.1。
    public static func normalize(_ address: String) throws -> URL {
        let input = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let bare = !input.contains("://")
        let addressText = bare ? "https://" + input : input
        guard var parts = URLComponents(string: addressText),
              let scheme = parts.scheme?.lowercased(), let host = parts.host?.lowercased(),
              !bare || (host.contains(".") && !host.hasPrefix(".") && !host.contains("..")),
              !input.dropLast(input.hasSuffix("/") ? 1 : 0).hasSuffix(":"),
              !host.isEmpty, parts.percentEncodedHost?.contains("%") == false,
              parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil,
              parts.percentEncodedPath.isEmpty || parts.percentEncodedPath == "/",
              parts.port.map({ (1...65535).contains($0) }) ?? true,
              scheme == "https" || (scheme == "http" && ["127.0.0.1", "localhost"].contains(host))
        else { throw APIError.invalidServerAddress }
        parts.scheme = scheme
        parts.host = host
        parts.path = ""
        guard let url = parts.url else { throw APIError.invalidServerAddress }
        return url
    }

    private func fetch<Value: Decodable>(_ origin: URL, path: String) async throws -> Value {
        let response = try await transport.send(URLRequest(url: origin.appending(path: path)))
        guard response.statusCode == 200 else { throw APIError.status(response) }
        return try decodeJSON(Value.self, from: response.body)
    }

    private static func endpoint(_ value: String, on origin: URL) throws -> URL {
        guard var parts = URLComponents(string: value),
              parts.query == nil, parts.fragment == nil, parts.user == nil, parts.password == nil,
              parts.percentEncodedPath.hasPrefix("/"), let url = parts.url
        else { throw APIError.invalidMetadata }
        parts.path = ""
        guard parts.url == origin else { throw APIError.invalidMetadata }
        return url
    }

    private struct Health: Decodable {
        let apiLevel: Int?
    }

    private struct ResourceMetadata: Decodable {
        let resource: String
        let authorization_servers: [String]
    }

    private struct AuthorizationMetadata: Decodable {
        let issuer: String
        let authorization_endpoint: String
        let token_endpoint: String
        let registration_endpoint: String
        let revocation_endpoint: String
    }
}
