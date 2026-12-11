// 用每个同步测试独立的示例 origin 和 URLProtocol 拦截 HTTP 请求。
import Foundation
import Synchronization
import ObiNetwork

struct StubRequest: Sendable {
    let url: URL
    let method: String?
    let headers: [String: String]
    let body: Data?

    init(_ request: URLRequest) throws {
        guard let url = request.url else { throw URLError(.badURL) }
        self.url = url
        method = request.httpMethod
        headers = request.allHTTPHeaderFields ?? [:]
        if let stream = request.httpBodyStream, request.httpBody == nil {
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while true {
                let count = stream.read(&buffer, maxLength: buffer.count)
                guard count >= 0 else { throw stream.streamError ?? URLError(.cannotDecodeRawData) }
                if count == 0 { break }
                data.append(contentsOf: buffer.prefix(count))
            }
            body = data
        } else {
            body = request.httpBody
        }
    }

    var since: String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "since" }?.value
    }

    func header(_ name: String) -> String? {
        headers.first { $0.key.lowercased() == name.lowercased() }?.value
    }
}

struct StubReply: Sendable {
    let status: Int
    let body: Data
    let headers: [String: String]
    let untilCancelled: Bool

    init(
        _ status: Int = 200, _ json: String = "", headers: [String: String] = [:], untilCancelled: Bool = false
    ) {
        self.status = status
        body = Data(json.utf8)
        self.headers = headers
        self.untilCancelled = untilCancelled
    }
}

private final class StubURLProtocol: URLProtocol {
    typealias Handler = @Sendable (StubRequest) throws -> StubReply

    static let handlers = Mutex<[String: (load: Handler, stop: @Sendable (URL) -> Void)]>([:])

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let request = try StubRequest(request)
            let handler = Self.handlers.withLock { $0[request.url.host ?? ""]?.load }
            guard let handler else { throw URLError(.unsupportedURL) }
            let reply = try handler(request)
            if reply.untilCancelled { return }
            let response = HTTPURLResponse(
                url: request.url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            if !reply.body.isEmpty { client?.urlProtocol(self, didLoad: reply.body) }
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {
        guard let url = request.url else { return }
        Self.handlers.withLock { $0[url.host ?? ""]?.stop }?(url)
    }
}

final class StubServer: Sendable {
    typealias Override = @Sendable (StubRequest) throws -> StubReply?

    private final class Log: Sendable {
        let requests = Mutex<[StubRequest]>([])
        let stopped = Mutex<[URL]>([])
    }

    let origin: String
    let session: URLSession
    private let host: String
    private let log = Log()

    init(override: @escaping Override = { _ in nil }) {
        let host = "obi-\(UUID().uuidString.lowercased()).obi.example.com"
        let origin = "https://" + host
        self.host = host
        self.origin = origin
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        session = URLSession(configuration: config)

        let log = self.log
        let handler: StubURLProtocol.Handler = { request in
            log.requests.withLock { $0.append(request) }
            if let reply = try override(request) { return reply }
            switch request.url.path {
            case "/api/health":
                return StubReply(200, #"{"ok":true,"apiLevel":1}"#)
            case "/.well-known/oauth-protected-resource/api":
                return StubReply(200, """
                    {"resource":"\(origin)/api","authorization_servers":["\(origin)"],"scopes_supported":["app:ledger"]}
                    """)
            case "/.well-known/oauth-authorization-server":
                return StubReply(200, """
                    {"issuer":"\(origin)","authorization_endpoint":"\(origin)/oauth/authorize",
                    "token_endpoint":"\(origin)/oauth/token","registration_endpoint":"\(origin)/oauth/register",
                    "revocation_endpoint":"\(origin)/oauth/revoke"}
                    """)
            case "/oauth/register":
                return StubReply(201, #"{"client_id":"ios-client"}"#)
            case "/oauth/token":
                return StubReply(200, """
                    {"access_token":"stub-access","refresh_token":"stub-refresh","expires_in":900,"token_type":"Bearer"}
                    """)
            default:
                throw URLError(.unsupportedURL)
            }
        }
        StubURLProtocol.handlers.withLock { $0[host] = (handler, { url in log.stopped.withLock { $0.append(url) } }) }
    }

    deinit {
        session.invalidateAndCancel()
        StubURLProtocol.handlers.withLock { $0[host] = nil }
    }

    func discover() async throws -> DiscoveredServer {
        try await ServerDiscovery(session: session).discover(origin + "/")
    }

    func requests(to path: String? = nil) -> [StubRequest] {
        log.requests.withLock { requests in
            guard let path else { return requests }
            return requests.filter { $0.url.path == path }
        }
    }

    func stoppedRequests(to path: String) -> Int {
        log.stopped.withLock { $0.count { $0.path == path } }
    }
}
