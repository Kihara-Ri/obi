// 没有服务器时由本机账本回答同样的 /api 请求，上层不区分来源。
import Foundation

/// 在本机处理账本请求。请求的路径、查询、正文与请求头和发给服务器的完全一致。
public protocol LocalResponder: Sendable {
    /// 返回与服务器同形的响应，校验失败用对应的状态码和 `error` 文案表示。
    func respond(to request: URLRequest) async throws -> APIResponse
}

extension APIResponse {
    /// 由本机组成一份响应，响应头键须为小写。
    public init(status: Int, body: Data, headers: [String: String] = [:]) {
        self.init(statusCode: status, body: body, headers: headers)
    }
}
