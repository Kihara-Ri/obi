// 装配同一账户的 API 与增量客户端，并在退出时尽力撤销服务器授权。
import Foundation
import ObiNetwork

struct LedgerConnection {
    let server: DiscoveredServer
    let api: APIClient
    let sync: SyncAPI
    let authorization: LedgerAuthorizationObserver

    @MainActor
    init(server: DiscoveredServer, tokens: any TokenStore, session: URLSession) {
        self.server = server
        let authorization = LedgerAuthorizationObserver()
        self.authorization = authorization
        api = APIClient(tokenProvider: TokenProvider(server: server, store: tokens, session: session), session: session) { client in
            await authorization.requiresLogin(from: client)
        }
        sync = SyncAPI(client: api)
    }

    func revoke(_ credentials: OAuthTokens, session: URLSession) async {
        let token = credentials.refreshToken ?? credentials.accessToken
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard let encodedToken = token.addingPercentEncoding(withAllowedCharacters: unreserved),
              let encodedClient = credentials.clientID.addingPercentEncoding(withAllowedCharacters: unreserved)
        else { return }
        var request = URLRequest(url: server.revocationEndpoint, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("client_id=\(encodedClient)&token=\(encodedToken)".utf8)
        _ = try? await session.data(for: request, delegate: RejectRevocationRedirects())
    }
}

@MainActor
final class LedgerAuthorizationObserver {
    weak var ledger: LedgerModel?

    func requiresLogin(from client: APIClient) {
        ledger?.refreshAfterAuthorizationFailure(from: client)
    }
}

private final class RejectRevocationRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

extension DiscoveredServer {
    func isValid(for expectedOrigin: URL) throws -> Bool {
        guard origin == expectedOrigin, try ServerDiscovery.normalize(origin.absoluteString) == origin,
              apiLevel >= 1, resource == origin.appending(path: "api")
        else { return false }
        return [authorizationEndpoint, tokenEndpoint, registrationEndpoint, revocationEndpoint].allSatisfy {
            guard var parts = URLComponents(url: $0, resolvingAgainstBaseURL: false),
                  parts.percentEncodedPath.hasPrefix("/"), parts.user == nil, parts.password == nil,
                  parts.query == nil, parts.fragment == nil
            else { return false }
            parts.path = ""
            return parts.url == origin
        }
    }
}
