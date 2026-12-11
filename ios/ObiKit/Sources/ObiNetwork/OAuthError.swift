// 应用 OAuth 注册、回调和令牌接口的类型化错误。
import Foundation
import Security

/// 应用授权特有的错误。
public enum OAuthError: LocalizedError, Equatable, Sendable {
    /// 私有 scheme 须是小写反向域名。
    case invalidCallbackScheme
    /// 回调地址或参数结构与本次授权不符。
    case invalidCallback
    /// 回调缺少匹配的 state。
    case stateMismatch
    /// 回调缺少匹配的 iss。
    case issuerMismatch
    /// 用户拒绝授权。
    case accessDenied
    /// 授权成功回调缺少授权码。
    case missingCode
    /// 授权服务器返回的 OAuth 错误。
    case server(code: String, description: String?)
    /// 系统无法生成安全随机数。
    case randomnessUnavailable(OSStatus)

    /// 返回面向用户的授权错误说明。
    public var errorDescription: String? {
        switch self {
        case .invalidCallbackScheme: "应用回调 scheme 无效"
        case .invalidCallback: "授权回调地址或参数无效"
        case .stateMismatch: "授权回调与当前请求不匹配"
        case .issuerMismatch: "授权回调来自其他服务器或缺少服务器标识"
        case .accessDenied: "未授予 Obi 访问权限"
        case .missingCode: "授权回调缺少授权码"
        case .server(let code, let description): description ?? "授权失败（\(code)）"
        case .randomnessUnavailable: "无法生成安全授权参数"
        }
    }
}

struct OAuthFailure: Decodable {
    let error: String
    let error_description: String?

    static func checked(_ response: APIResponse, success: Int) throws -> Data {
        if response.statusCode == success { return response.body }
        if (400..<500).contains(response.statusCode),
           let failure = try? JSONDecoder().decode(Self.self, from: response.body) {
            throw OAuthError.server(code: failure.error, description: failure.error_description)
        }
        throw APIError.status(response)
    }
}
