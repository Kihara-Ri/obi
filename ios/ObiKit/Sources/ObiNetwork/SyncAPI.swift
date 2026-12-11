// 按持久游标拉取增量，向上层交付原始 JSON 或 304。
import Foundation

/// 一次增量拉取的原始正文和 ETag，供上层拼装及条件请求。
public enum SyncPull: Equatable, Sendable {
    /// 服务器返回 200 和待应用的 JSON。ETag 只适合同一 since 请求。
    case changes(Data, etag: String?)
    /// 同一请求的正文未变化。
    case notModified(etag: String?)
}

/// 访问持久增量接口，游标作为不透明字符串传递。
public struct SyncAPI: Sendable {
    private let client: APIClient

    /// 用账本 API 客户端创建同步接口。
    public init(client: APIClient) {
        self.client = client
    }

    /// 省略 cursor 时拉取整份状态，etag 应来自同一 cursor 的响应。
    public func changes(since cursor: String?, etag: String?) async throws -> SyncPull {
        let query = cursor.map { [URLQueryItem(name: "since", value: $0)] } ?? []
        let response = try await client.get("/api/sync/changes", query: query, ifNoneMatch: etag)
        switch response.statusCode {
        case 200: return .changes(response.body, etag: response.etag)
        case 304: return .notModified(etag: response.etag ?? etag)
        default: throw APIError.invalidResponse
        }
    }
}
