// 检查动态注册、PKCE 官方向量、授权参数、回调和换令牌表单。
import Foundation
import Testing
@testable import ObiNetwork

let callbackScheme = "test.example.obi"

@Test func pkceRFC7636AppendixB() throws {
    let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
    #expect(PKCE.challenge(for: verifier) == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    let random = try PKCE.generateVerifier()
    #expect(random.range(of: #"\A[A-Za-z0-9._~-]{43,128}\z"#, options: .regularExpression) != nil)
    #expect(try PKCE.generateVerifier() != random)
}

@Test func registersPublicNativeClient() async throws {
    let stub = StubServer { request in
        request.url.path == "/oauth/register" ? StubReply(201, #"{"client_id":"fixture-client"}"#) : nil
    }
    let server = try await stub.discover()
    let client = ClientRegistration(session: stub.session)
    #expect(try await client.register(at: server, callbackScheme: callbackScheme, clientName: "Obi iPhone 示例")
        == "fixture-client")
    let request = try #require(stub.requests(to: "/oauth/register").only)
    #expect(request.method == "POST")
    #expect(request.header("Content-Type") == "application/json")
    let data = try #require(request.body)
    let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(Set(json.keys) == [
        "application_type", "token_endpoint_auth_method", "grant_types", "redirect_uris", "client_name",
    ])
    #expect(json["application_type"] as? String == "native")
    #expect(json["token_endpoint_auth_method"] as? String == "none")
    #expect(json["grant_types"] as? [String] == ["authorization_code", "refresh_token"])
    #expect(json["redirect_uris"] as? [String] == [callbackScheme + ":/oauth"])
    #expect(json["client_name"] as? String == "Obi iPhone 示例")
}

@Test(arguments: ["https", "Test.example.obi", "test.example.obi:/x", "test._obi", "test.-obi"])
func rejectsInvalidCallbackScheme(scheme: String) async throws {
    let stub = StubServer()
    let server = try await stub.discover()
    await #expect(throws: OAuthError.invalidCallbackScheme) {
        try await ClientRegistration(session: stub.session).register(at: server, callbackScheme: scheme, clientName: "Obi")
    }
    #expect(stub.requests(to: "/oauth/register").isEmpty)
}

@Test func validatesAuthorizationAndExchangesCode() async throws {
    let stub = StubServer { request in
        request.url.path == "/oauth/token"
            ? StubReply(200, #"{"access_token":"access","token_type":"Bearer","expires_in":900,"scope":"app:ledger"}"#)
            : nil
    }
    let server = try await stub.discover()
    let clientID = "id+ &中文"
    let flow = try AuthorizationSession(server: server, clientID: clientID, callbackScheme: callbackScheme)
    let url = flow.authorizationURL
    #expect(url.path == "/oauth/authorize")
    let params = try #require(url.query()).formParameters()
    #expect(Set(params.keys) == [
        "response_type", "client_id", "redirect_uri", "scope", "state", "code_challenge", "code_challenge_method", "resource",
    ])
    #expect(params["response_type"] == "code")
    #expect(params["client_id"] == clientID)
    #expect(params["redirect_uri"] == callbackScheme + ":/oauth")
    #expect(params["scope"] == "app:ledger")
    #expect(params["code_challenge_method"] == "S256")
    #expect(params["resource"] == server.resource.absoluteString)
    let state = try #require(params["state"])
    #expect(state.count >= 43)
    let secondFlow = try AuthorizationSession(server: server, clientID: clientID, callbackScheme: callbackScheme)
    #expect(try #require(secondFlow.authorizationURL.query()).formParameters()["state"] != state)

    let code = "code+ &/中文"
    let callback = makeCallback(state: state, issuer: stub.origin, extra: [.init(name: "code", value: code)])
    #expect(try flow.authorizationCode(from: callback) == code)
    let start = Date()
    let tokens = try await flow.exchange(callback: callback, session: stub.session)
    #expect(tokens.accessToken == "access")
    #expect(tokens.refreshToken == nil)
    #expect(tokens.clientID == clientID)
    #expect(tokens.expiresAt >= start.addingTimeInterval(900))
    #expect(tokens.expiresAt <= Date().addingTimeInterval(900))
    let request = try #require(stub.requests(to: "/oauth/token").only)
    #expect(request.method == "POST")
    #expect(request.header("Content-Type") == "application/x-www-form-urlencoded")
    #expect(request.header("Authorization") == nil)
    let form = String(decoding: try #require(request.body), as: UTF8.self)
    #expect(form.contains("code=code%2B+%26%2F"))
    let fields = form.formParameters()
    let verifier = try #require(fields["code_verifier"])
    #expect(fields == [
        "grant_type": "authorization_code", "code": code, "redirect_uri": callbackScheme + ":/oauth",
        "client_id": clientID, "code_verifier": verifier, "resource": server.resource.absoluteString,
    ])
    #expect(params["code_challenge"] == PKCE.challenge(for: verifier))
}

@Test func rejectsUntrustedOrMissingCallbackFields() async throws {
    let stub = StubServer()
    let server = try await stub.discover()
    let flow = try AuthorizationSession(server: server, clientID: "fixture-client", callbackScheme: callbackScheme)
    let params = try #require(flow.authorizationURL.query()).formParameters()
    let state = try #require(params["state"])
    let code = URLQueryItem(name: "code", value: "fixture-code")
    let denied = URLQueryItem(name: "error", value: "access_denied")
    #expect(throws: OAuthError.stateMismatch) {
        try flow.authorizationCode(from: makeCallback(state: "wrong", issuer: stub.origin, extra: [denied]))
    }
    #expect(throws: OAuthError.issuerMismatch) {
        try flow.authorizationCode(from: makeCallback(state: state, issuer: "https://other.example.test", extra: [code]))
    }
    #expect(throws: OAuthError.issuerMismatch) {
        try flow.authorizationCode(from: makeCallback(state: state, issuer: nil, extra: [code]))
    }
    #expect(throws: OAuthError.accessDenied) {
        try flow.authorizationCode(from: makeCallback(state: state, issuer: stub.origin, extra: [denied]))
    }
    #expect(throws: OAuthError.missingCode) {
        try flow.authorizationCode(from: makeCallback(state: state, issuer: stub.origin, extra: []))
    }
    #expect(throws: OAuthError.invalidCallback) {
        try flow.authorizationCode(from: makeCallback(state: state, issuer: stub.origin, extra: [code, code]))
    }
    #expect(throws: OAuthError.invalidCallback) {
        try flow.authorizationCode(from: makeCallback(state: state, issuer: stub.origin, extra: [code], path: "/wrong"))
    }
    let failure = OAuthError.server(code: "temporarily_unavailable", description: "稍后再试")
    #expect(throws: failure) {
        try flow.authorizationCode(from: makeCallback(state: state, issuer: stub.origin, extra: [
            .init(name: "error", value: "temporarily_unavailable"), .init(name: "error_description", value: "稍后再试"),
        ]))
    }
}

private func makeCallback(state: String, issuer: String?, extra: [URLQueryItem], path: String = "/oauth") -> URL {
    var callback = URLComponents(string: callbackScheme + ":" + path)!
    callback.queryItems = [
        .init(name: "state", value: state), .init(name: "iss", value: issuer),
    ] + extra
    callback.percentEncodedQuery = callback.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    return callback.url!
}

extension String {
    func formParameters() -> [String: String] {
        var parts = URLComponents()
        parts.percentEncodedQuery = replacingOccurrences(of: "+", with: "%20")
        return Dictionary(uniqueKeysWithValues: (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }
}

extension Array {
    var only: Element? { count == 1 ? first : nil }
}
