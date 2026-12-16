// Obi 自有账本的原生动态码登录。仅向已确认的同一服务器提交，审批后销毁临时登录会话。
import Foundation

/// 用户在原生表单中确认的账本、一次性动态码与授权期限。
public struct NativeAuthorization: WebAuthenticating {
    private let origin: URL
    private let code: String
    private let remember: Bool
    private let transport: HTTPTransport

    public init(origin: URL, code: String, remember: Bool) {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        self.init(origin: origin, code: code, remember: remember, session: URLSession(configuration: config))
    }

    init(origin: URL, code: String, remember: Bool, session: URLSession) {
        self.origin = origin
        self.code = code
        self.remember = remember
        transport = HTTPTransport(session: session)
    }

    private struct Consent: Decodable {
        struct Scope: Decodable { let id: String }
        let scopes: [Scope]
        let clientId: String
        let redirectUri: String
        let renewable: Bool
        let csrf: String
    }

    private struct Decision: Decodable { let redirect: URL }

    public func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        guard code.wholeMatch(of: /[0-9]{6}/) != nil,
              try ServerDiscovery.normalize(origin.absoluteString) == origin,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = parts.queryItems else { throw APIError.invalidMetadata }
        parts.query = nil
        let callback = try ClientRegistration.redirectURI(for: callbackScheme).absoluteString
        var fields: [String: String] = [:]
        for item in items {
            guard fields.updateValue(item.value ?? "", forKey: item.name) == nil else { throw APIError.invalidMetadata }
        }
        guard parts.url == origin.appending(path: "oauth/authorize"),
              fields["scope"] == "app:ledger", fields["resource"] == origin.absoluteString + "/api",
              fields["redirect_uri"] == callback, fields["code_challenge_method"] == "S256",
              let clientID = fields["client_id"], !clientID.isEmpty else { throw APIError.invalidMetadata }

        // 只读服务器签发的请求号，不跟随 303、不加载 HTML。
        let start = try await transport.send(URLRequest(url: url))
        let prefix = "/oauth/consent#request="
        guard start.statusCode == 303, let location = start.header("Location"), location.hasPrefix(prefix)
        else { throw APIError.invalidResponse }
        let handle = String(location.dropFirst(prefix.count))
        guard handle.wholeMatch(of: /[a-zA-Z0-9_-]{43}/) != nil else { throw APIError.invalidResponse }

        let login = try await request("api/login", body: ["code": code])
        guard let field = login.header("Set-Cookie"),
              let cookie = field.split(separator: ";").first.map(String.init),
              cookie.wholeMatch(of: /album_session=[a-zA-Z0-9_-]{43}/) != nil
        else { throw APIError.invalidResponse }
        do {
            let result = try await approve(handle, clientID: clientID, callback: callback, cookie: cookie)
            await logout(cookie)
            return result
        } catch {
            await logout(cookie)
            throw error
        }
    }

    private func approve(_ handle: String, clientID: String, callback: String, cookie: String) async throws -> URL {
        let reply = try await request("api/oauth/consent", cookie: cookie, handle: handle)
        let consent = try decodeJSON(Consent.self, from: reply.body)
        guard consent.clientId == clientID, consent.redirectUri == callback,
              consent.scopes.map(\.id) == ["app:ledger"], !consent.csrf.isEmpty,
              !remember || consent.renewable else { throw APIError.invalidMetadata }
        try Task.checkCancellation()
        let decision = try await request("api/oauth/consent", cookie: cookie, body: [
            "request": handle, "csrf": consent.csrf, "decision": remember ? "remember" : "once"
        ])
        // AuthorizationSession 继续校验私有回调地址、state 和 iss，并以原 PKCE verifier 兑换。
        return try decodeJSON(Decision.self, from: decision.body).redirect
    }

    private func logout(_ cookie: String) async {
        _ = await Task {
            try? await request("api/logout", cookie: cookie, body: [:])
        }.value
    }

    private func request(_ path: String, cookie: String? = nil, handle: String? = nil,
                         body: [String: String]? = nil) async throws -> APIResponse {
        var url = origin.appending(path: path)
        if let handle { url.append(queryItems: [.init(name: "request", value: handle)]) }
        var request = URLRequest(url: url, timeoutInterval: path == "api/logout" ? 5 : 30)
        if let cookie { request.setValue(cookie, forHTTPHeaderField: "Cookie") }
        if let body {
            request.httpMethod = "POST"
            request.setValue(origin.absoluteString, forHTTPHeaderField: "Origin")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let reply = try await transport.send(request)
        guard reply.statusCode == 200 else { throw APIError.status(reply) }
        return reply
    }
}
