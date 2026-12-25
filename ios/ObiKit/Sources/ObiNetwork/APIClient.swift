// 带应用 Bearer 的账本 JSON 请求，保留原始字节并处理一次认证重试。
import Foundation

/// 使用已发现的服务器和共享令牌提供者请求 Obi API。
public actor APIClient {
    private let tokenProvider: TokenProvider?
    private let responder: (any LocalResponder)?
    private let origin: URL
    private let transport: HTTPTransport
    private let onRequiresLogin: @Sendable (APIClient) async -> Void

    /// 绑定服务器会话，可注入测试传输。
    public init(tokenProvider: TokenProvider, session: URLSession = .shared,
                onRequiresLogin: @escaping @Sendable (APIClient) async -> Void = { _ in }) {
        self.tokenProvider = tokenProvider
        responder = nil
        origin = tokenProvider.origin
        transport = HTTPTransport(session: session)
        self.onRequiresLogin = onRequiresLogin
    }

    /// 由本机账本回答请求，不联网，也不需要授权。
    public init(local responder: any LocalResponder, origin: URL) {
        tokenProvider = nil
        self.responder = responder
        self.origin = origin
        transport = HTTPTransport(session: .shared)
        onRequiresLogin = { _ in }
    }

    /// 暂停取得令牌，并等待正在进行的续期保存凭据。
    public func suspendAuthorization() async { await tokenProvider?.suspend() }

    /// 账户更换未能落盘时恢复原客户端的授权。
    public func resumeAuthorization() async { await tokenProvider?.resume() }

    /// GET API 原始响应（包括图片字节），可发送 If-None-Match，正常返回 304。
    public func get(
        _ path: String, query: [URLQueryItem] = [], ifNoneMatch: String? = nil
    ) async throws -> APIResponse {
        var request = try makeRequest(path, query: query)
        request.httpMethod = "GET"
        request.setValue(ifNoneMatch, forHTTPHeaderField: "If-None-Match")
        return try await send(request)
    }

    /// POST 已编码的 JSON 原始字节。鉴权重试复用同一正文和操作标识。
    /// `progress` 收到正文已发出的比例，重试时从头开始。
    /// `occurredAt` 是离线操作当时的时间，服务器据此记账（D-074）。
    public func post(
        _ path: String, body: Data, idempotencyKey: String? = nil, occurredAt: Int? = nil, query: [URLQueryItem] = [],
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> APIResponse {
        var request = try makeRequest(path, query: query)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        request.setValue(occurredAt.map(String.init), forHTTPHeaderField: "Operation-Time")
        request.httpBody = body
        return try await send(request, progress: progress)
    }

    /// 仅在线确认后上传本地备份副本。文件由调用方持有至请求结束，不进入离线重试队列。
    public func restoreBackup(file: URL, archive: Bool) async throws -> APIResponse {
        guard file.isFileURL else { throw APIError.invalidAPIPath }
        var request = try makeRequest(archive ? "/api/restore-archive" : "/api/restore", query: [])
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        request.setValue(archive ? "application/zip" : "application/json", forHTTPHeaderField: "Content-Type")
        return try await send(request, file: file)
    }

    private func makeRequest(_ path: String, query: [URLQueryItem]) throws -> URLRequest {
        guard path.hasPrefix("/api/"), let parsed = URLComponents(string: path),
              parsed.query == nil, parsed.fragment == nil,
              parsed.path.hasPrefix("/api/"), !parsed.path.contains("\\"),
              !parsed.path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
              var url = URLComponents(url: origin, resolvingAgainstBaseURL: false)
        else { throw APIError.invalidAPIPath }

        url.percentEncodedPath = parsed.percentEncodedPath
        if !query.isEmpty { url.percentEncodedQuery = encodedParameters(query) }
        guard let endpoint = url.url else { throw APIError.invalidAPIPath }
        var request = URLRequest(url: endpoint)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func send(_ request: URLRequest, file: URL? = nil,
                      progress: (@Sendable (Double) -> Void)? = nil) async throws -> APIResponse {
        do {
            return try await sendAuthorized(request, file: file, progress: progress)
        } catch APIError.requiresLogin {
            await onRequiresLogin(self)
            throw APIError.requiresLogin
        }
    }

    private func sendAuthorized(_ original: URLRequest, file: URL?,
                                progress: (@Sendable (Double) -> Void)?) async throws -> APIResponse {
        if let responder { return try Self.accepted(try await responder.respond(to: original), method: original.httpMethod) }
        guard let tokenProvider else { throw APIError.requiresLogin }
        var request = original
        let accessToken = try await tokenProvider.accessToken()
        try Task.checkCancellation()
        request.setValue("Bearer " + accessToken, forHTTPHeaderField: "Authorization")
        var response = try await transport.send(request, file: file, progress: progress)
        if response.statusCode == 401, Self.invalidToken(response) {
            let renewed = try await tokenProvider.accessToken(rejectedToken: accessToken)
            try Task.checkCancellation()
            request.setValue("Bearer " + renewed, forHTTPHeaderField: "Authorization")
            response = try await transport.send(request, file: file, progress: progress)
        }

        return try Self.accepted(response, method: request.httpMethod)
    }

    private static func accepted(_ response: APIResponse, method: String?) throws -> APIResponse {
        if (200..<300).contains(response.statusCode) || (method == "GET" && response.statusCode == 304) { return response }
        throw APIError.status(response)
    }

    private static func invalidToken(_ response: APIResponse) -> Bool {
        guard let field = response.header("WWW-Authenticate"),
              let scheme = field.range(of: #"\A(?i:Bearer)[ \t]+"#, options: .regularExpression)
        else { return false }
        return field[scheme.upperBound...].split(separator: ",").contains {
            $0.trimmingCharacters(in: .whitespaces).range(
                of: #"\A(?i:error)[ \t]*=[ \t]*(?:"invalid_token"|invalid_token)\z"#,
                options: .regularExpression
            ) != nil
        }
    }
}
