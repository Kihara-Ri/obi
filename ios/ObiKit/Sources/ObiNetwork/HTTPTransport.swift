// 共享的 URLSession 传输、响应头读取和参数编码。
import Foundation

struct HTTPTransport: Sendable {
    let session: URLSession

    func send(_ request: URLRequest, file: URL? = nil,
              progress: (@Sendable (Double) -> Void)? = nil) async throws -> APIResponse {
        var request = request
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.httpShouldHandleCookies = false
        let data: Data
        let rawResponse: URLResponse
        do {
            if let file {
                (data, rawResponse) = try await session.upload(for: request, fromFile: file, delegate: RequestDelegate(progress: progress))
            } else {
                (data, rawResponse) = try await session.data(for: request, delegate: RequestDelegate(progress: progress))
            }
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw APIError.timedOut
            case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost,
                 .dnsLookupFailed, .networkConnectionLost, .internationalRoamingOff,
                 .dataNotAllowed:
                throw APIError.networkUnavailable(error.code)
            default: throw APIError.transport(error.code)
            }
        }

        guard let response = rawResponse as? HTTPURLResponse else { throw APIError.invalidResponse }
        var headers: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            if let name = key as? String, let field = value as? String {
                headers[name.lowercased()] = field
            }
        }
        return APIResponse(statusCode: response.statusCode, body: data, headers: headers)
    }
}

private final class RequestDelegate: NSObject, URLSessionTaskDelegate {
    private let progress: (@Sendable (Double) -> Void)?

    init(progress: (@Sendable (Double) -> Void)?) { self.progress = progress }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard totalBytesExpectedToSend > 0 else { return }
        progress?(min(1, Double(totalBytesSent) / Double(totalBytesExpectedToSend)))
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        // URLSession 可能把原请求和凭据带到重定向目标。
        completionHandler(nil)
    }
}

func encodedParameters(_ items: [URLQueryItem], form: Bool = false) -> String {
    let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    func encode(_ value: String) -> String {
        // Swift 字符串总能编码为 UTF-8。尤其要转义 +，避免服务器将其解码为空格。
        let escaped = value.addingPercentEncoding(withAllowedCharacters: unreserved)!
        return form ? escaped.replacingOccurrences(of: "%20", with: "+") : escaped
    }

    return items.map { item in
        let name = encode(item.name)
        guard let value = item.value else { return name }
        return name + "=" + encode(value)
    }.joined(separator: "&")
}

func decodeJSON<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
    do {
        return try JSONDecoder().decode(type, from: data)
    } catch {
        throw APIError.invalidResponse
    }
}
