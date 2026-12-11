// 用 URLProtocol 测试真实 APIClient 入口，全程只使用示例服务器地址。
import Foundation
import ObiCore
@testable import ObiEntry
import ObiNetwork
import Synchronization

struct EntryRequest: Sendable {
    let url: URL
    let method: String
    let authorization: String?
    let body: JSONValue?
    var path: String { url.path }

    init(_ request: URLRequest) throws {
        guard let url = request.url else { throw URLError(.badURL) }
        self.url = url
        method = request.httpMethod ?? ""
        authorization = request.value(forHTTPHeaderField: "Authorization")
        if let data = request.httpBody { body = try JSONValue(data: data) }
        else if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var data = Data()
            var chunk = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = stream.read(&chunk, maxLength: chunk.count)
                if count < 0 { throw URLError(.cannotDecodeRawData) }
                if count == 0 { break }
                data.append(contentsOf: chunk.prefix(count))
            }
            body = try JSONValue(data: data)
        } else { body = nil }
    }
}

struct EntryReply: Sendable {
    let status: Int
    let body: String
    let delay: TimeInterval

    init(_ status: Int = 200, _ body: String = "{}", delay: TimeInterval = 0) {
        self.status = status
        self.body = body
        self.delay = delay
    }
}

private final class EntryURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (EntryRequest) throws -> EntryReply
    static let stubs = Mutex<[String: Handler]>([:])
    private let stopped = Mutex(false)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let request = try EntryRequest(request)
            let handler = Self.stubs.withLock { $0[request.url.host ?? ""] }
            guard let handler else { throw URLError(.unsupportedURL) }
            let reply = try handler(request)
            if reply.delay > 0 {
                DispatchQueue.global().asyncAfter(deadline: .now() + reply.delay) { [weak self] in
                    self?.deliver(reply, url: request.url)
                }
            } else {
                deliver(reply, url: request.url)
            }
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    private func deliver(_ reply: EntryReply, url: URL) {
        guard !stopped.withLock({ $0 }) else { return }
        guard let response = HTTPURLResponse(url: url, statusCode: reply.status,
                                             httpVersion: "HTTP/1.1", headerFields: nil)
        else { client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse)); return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() { stopped.withLock { $0 = true } }
}

struct EntryHTTPStub: Sendable {
    private let server: EntryTestServer
    var api: APIClient { server.api }
    let catalog: CatalogService

    init(timeout: Duration = .seconds(70), handler: @escaping @Sendable (EntryRequest) throws -> EntryReply) throws {
        let server = try EntryTestServer(handler: handler)
        self.server = server
        // 录入模型与进行中的查询可以活得比创建它们的夹具更久。
        catalog = CatalogService(clientProvider: { server.api }, timeout: timeout)
    }

    func requests(_ path: String? = nil) -> [EntryRequest] { server.requests(path) }
}

private final class EntryTestServer: Sendable {
    private final class Log: Sendable {
        let requests = Mutex<[EntryRequest]>([])
    }

    private let log = Log()
    private let host = "obi-\(UUID().uuidString.lowercased()).example.test"
    private let session: URLSession
    let api: APIClient

    init(handler: @escaping @Sendable (EntryRequest) throws -> EntryReply) throws {
        let origin = "https://" + host
        let decoded = try JSONDecoder().decode(DiscoveredServer.self, from: Data("""
            {"origin":"\(origin)","apiLevel":1,"resource":"\(origin)/api",
            "authorizationEndpoint":"\(origin)/oauth/authorize","tokenEndpoint":"\(origin)/oauth/token",
            "registrationEndpoint":"\(origin)/oauth/register","revocationEndpoint":"\(origin)/oauth/revoke"}
            """.utf8))
        let store = InMemoryTokenStore()
        store.save(.init(accessToken: "entry-test-token", refreshToken: nil,
                         expiresAt: Date().addingTimeInterval(600), clientID: "entry-test-client"), for: decoded.origin)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EntryURLProtocol.self]
        session = URLSession(configuration: configuration)
        let provider = TokenProvider(server: decoded, store: store, session: session)
        api = APIClient(tokenProvider: provider, session: session)
        let log = self.log
        EntryURLProtocol.stubs.withLock { stubs in
            stubs[host] = { request in
                log.requests.withLock { $0.append(request) }
                return try handler(request)
            }
        }
    }

    deinit {
        session.invalidateAndCancel()
        EntryURLProtocol.stubs.withLock { $0[host] = nil }
    }

    func requests(_ path: String? = nil) -> [EntryRequest] {
        log.requests.withLock { items in items.filter { path == nil || $0.path == path } }
    }
}
