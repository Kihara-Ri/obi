// 封装 server/routes.py 的资料库与封面接口，保留原始候选和发行资料。
import Foundation
import ObiCore
import ObiNetwork

/// 一次条码或唱片编号查询的候选及各来源结果。
public struct CatalogLookup: Equatable, Sendable {
    /// 未经折叠的候选。
    public let candidates: [ReleaseCandidate]
    /// 按服务端顺序保存的来源结果。
    public let sources: JSONValue
}

/// 资料库及封面请求，共用账本的 APIClient。
public actor CatalogService {
    private let clientProvider: @Sendable () async -> APIClient?
    private let timeout: Duration
    var borrowed: [String: Task<JSONValue?, Never>] = [:]

    /// 绑定已授权的 API 客户端，单次请求总时限为 70 秒。
    public init(client: APIClient) {
        self.init(client: client, timeout: .seconds(70))
    }

    /// 每次请求从当前账本连接取得客户端，重新授权时继续使用同一份草稿。
    public init(clientProvider: @escaping @Sendable () async -> APIClient?) {
        self.init(clientProvider: clientProvider, timeout: .seconds(70))
    }

    init(client: APIClient, timeout: Duration) {
        self.init(clientProvider: { client }, timeout: timeout)
    }

    init(clientProvider: @escaping @Sendable () async -> APIClient?, timeout: Duration) {
        self.clientProvider = clientProvider
        self.timeout = timeout
    }

    /// 精确查条码。
    public func barcode(_ barcode: String, medium: LookupMedium = .auto, source: String = "") async throws -> CatalogLookup {
        try await lookup("/api/catalog/barcode", field: "barcode", value: barcode, medium: medium, source: source)
    }

    /// 精确查唱片编号。
    public func catalogNumber(_ number: String, medium: LookupMedium = .auto, source: String = "") async throws -> CatalogLookup {
        try await lookup("/api/catalog/number", field: "catalogNumber", value: number, medium: medium, source: source)
    }

    /// 读取指定发行版的完整资料。
    public func releaseDetails(id: String, medium: LookupMedium = .auto) async throws -> JSONValue {
        let result = try await get("/api/release-details", query: [
            .init(name: "id", value: id), .init(name: "medium", value: medium.rawValue),
        ])
        guard let info = result["releaseInfo"], info.objectMembers != nil else { throw APIError.invalidResponse }
        return info
    }

    /// 核对旧绑定是否仍对应修改后的条码。
    public func verifyBarcode(_ barcode: String, releaseID: String) async throws -> JSONValue {
        let result = try await post("/api/catalog/barcode/verify", textFields(["barcode": barcode, "releaseId": releaseID]))
        guard result["valid"]?.boolValue == true else { throw APIError.invalidResponse }
        return result
    }

    /// 在服务端暂存版本自己的正面图，返回封面引用。
    public func frontCover(id: String) async throws -> String {
        let result = try await get("/api/catalog/front-cover", query: [
            .init(name: "stash", value: "1"), .init(name: "id", value: id),
        ])
        return result.text("cover")
    }

    /// 让服务端下载并暂存封面，返回封面引用和来源。
    public func downloadCover(token: String) async throws -> JSONValue {
        try await post("/api/covers/download", textFields(["token": token]).with("stash", .bool(true)))
    }

    /// 查询用户主动换封面时的候选，沿用服务器来源与警告。
    public func searchCovers(title: String, artist: String, releaseID: String) async throws -> JSONValue {
        try await post("/api/covers/search", textFields([
            "title": title, "artist": artist, "country": "AUTO", "releaseId": releaseID,
        ]))
    }

    /// 取得买入日的服务器汇率报价，仅供表单预览。
    public func rate(on date: String) async throws -> JSONValue {
        try await get("/api/rate", query: [.init(name: "date", value: date)])
    }

    private func lookup(_ path: String, field: String, value: String, medium: LookupMedium,
                        source: String) async throws -> CatalogLookup {
        var fields = [field: value, "medium": medium.rawValue]
        if !source.isEmpty { fields["source"] = source }
        let result = try await post(path, textFields(fields))
        guard let items = result["candidates"]?.arrayValues,
              items.allSatisfy({ !$0.text("id").isEmpty && $0["releaseInfo"]?.objectMembers != nil })
        else { throw APIError.invalidResponse }
        return .init(candidates: items.map(ReleaseCandidate.init), sources: result["sources"] ?? .emptyObject)
    }

    func post(_ path: String, _ payload: JSONValue) async throws -> JSONValue {
        let body = try payload.encoded()
        return try await response { client in try await client.post(path, body: body) }
    }

    private func get(_ path: String, query: [URLQueryItem]) async throws -> JSONValue {
        try await response { client in try await client.get(path, query: query) }
    }

    private func sendWithCurrentClient(
        _ send: @Sendable (APIClient) async throws -> APIResponse
    ) async throws -> APIResponse {
        guard let client = await clientProvider() else { throw APIError.requiresLogin }
        try Task.checkCancellation()
        do {
            return try await send(client)
        } catch APIError.requiresLogin {
            // 旧连接的失败可能在重新授权后才到达。
            guard let current = await clientProvider() else { throw CancellationError() }
            try Task.checkCancellation()
            guard current !== client else { throw APIError.requiresLogin }
            return try await send(current)
        }
    }

    private func response(_ send: @escaping @Sendable (APIClient) async throws -> APIResponse) async throws -> JSONValue {
        // 共享的令牌续期不应被单个检索取消，也不能拖过资料库的总时限。
        try Task.checkCancellation()
        let (stream, continuation) = AsyncThrowingStream<APIResponse, Error>.makeStream()
        let request = Task {
            do {
                continuation.yield(try await sendWithCurrentClient(send))
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        let timer = Task { [timeout] in
            do {
                try await Task.sleep(for: timeout)
                continuation.finish(throwing: APIError.timedOut)
            } catch is CancellationError {
                // 请求已经结束。
            }
        }
        defer { request.cancel(); timer.cancel() }
        var iterator = stream.makeAsyncIterator()
        guard let reply = try await iterator.next() else { throw CancellationError() }
        let json = try JSONValue(data: reply.body)
        guard json.objectMembers != nil else { throw APIError.invalidResponse }
        return json
    }
}
