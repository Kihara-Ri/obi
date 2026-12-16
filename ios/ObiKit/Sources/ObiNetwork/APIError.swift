// Obi HTTP 调用的响应与错误，供同步和写操作队列判断后续动作。
import Foundation

/// 保留服务器返回的状态码、正文及响应头。
public struct APIResponse: Equatable, Sendable {
    /// HTTP 状态码。
    public let statusCode: Int
    /// 原始响应字节。
    public let body: Data
    /// 响应头，键统一为小写。
    public let headers: [String: String]

    /// 不区分大小写地读取指定响应头。
    public func header(_ name: String) -> String? {
        headers[name.lowercased()]
    }

    /// 响应对应的实体标签。
    public var etag: String? { header("ETag") }

    /// 服务器是否重放了此操作的回执。
    public var idempotentReplay: Bool { header("Idempotent-Replay")?.lowercased() == "true" }

    /// 服务器 JSON 中的 error 文案。
    public var serverMessage: String? {
        try? JSONDecoder().decode(ErrorBody.self, from: body).error
    }

    private struct ErrorBody: Decodable {
        let error: String
    }
}

/// 区分可重试的连接故障、登录状态与需要检查的服务器响应。
public enum APIError: LocalizedError, Equatable, Sendable {
    /// 输入的地址不是支持的服务器根地址。
    case invalidServerAddress
    /// OAuth 元数据与用户选定的服务器不一致。
    case invalidMetadata
    /// 服务器缺少或低于最小原生接口级别。
    case unsupportedAPILevel(found: Int?)
    /// 请求路径不属于账本 API。
    case invalidAPIPath
    /// 响应不符合预期的协议。
    case invalidResponse
    /// 服务器无法连接，可重试。
    case networkUnavailable(URLError.Code)
    /// 请求超时，可重试。
    case timedOut
    /// 其他传输错误，例如证书验证失败。
    case transport(URLError.Code)
    /// 当前调用需要重新登录。
    case requiresLogin
    /// 服务器返回 400，正文保留校验详情。
    case validationFailed(APIResponse)
    /// 服务器返回 409，正文区分业务冲突和原操作仍在处理。
    case conflict(APIResponse)
    /// 服务器返回 422，同一标识对应了不同请求。
    case idempotencyMismatch(APIResponse)
    /// 服务器返回 5xx。
    case serverError(APIResponse)
    /// 其他 HTTP 错误。
    case httpError(APIResponse)

    /// 用于向用户解释错误，优先保留服务器文案。
    public var errorDescription: String? {
        switch self {
        case .invalidServerAddress: "请输入服务器域名或 HTTPS 根地址"
        case .invalidMetadata: "服务器的应用授权配置无效"
        case .unsupportedAPILevel: "服务器版本过旧"
        case .invalidAPIPath: "账本接口路径无效"
        case .invalidResponse: "服务器响应格式无效"
        case .networkUnavailable: "无法连接服务器"
        case .timedOut: "请求超时"
        case .transport: "无法完成网络请求"
        case .requiresLogin: "需要重新登录"
        case .validationFailed(let response): response.serverMessage ?? "请求校验失败"
        case .conflict(let response): response.serverMessage ?? "操作冲突"
        case .idempotencyMismatch(let response): response.serverMessage ?? "同一操作标识对应了不同的请求"
        case .serverError(let response): response.serverMessage ?? "服务器处理请求失败"
        case .httpError(let response): response.serverMessage ?? "请求失败（HTTP \(response.statusCode)）"
        }
    }

    static func status(_ response: APIResponse) -> Self {
        switch response.statusCode {
        case 400: .validationFailed(response)
        case 401: .requiresLogin
        case 409: .conflict(response)
        case 422: .idempotencyMismatch(response)
        case 500...599: .serverError(response)
        default: .httpError(response)
        }
    }
}
