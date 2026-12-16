// 覆盖根地址、最低接口级别和三段同源服务器发现。
import Foundation
import Testing
@testable import ObiNetwork

@Test func discoversApplicationOAuth() async throws {
    let stub = StubServer()
    let server = try await stub.discover()
    #expect(server.origin.absoluteString == stub.origin)
    #expect(server.apiLevel == 1)
    #expect(server.resource.absoluteString == stub.origin + "/api")
    #expect(server.authorizationEndpoint.absoluteString == stub.origin + "/oauth/authorize")
    #expect(server.registrationEndpoint.absoluteString == stub.origin + "/oauth/register")
    #expect(server.tokenEndpoint.absoluteString == stub.origin + "/oauth/token")
    #expect(server.revocationEndpoint.absoluteString == stub.origin + "/oauth/revoke")
    #expect(stub.requests().map(\.url.path) == [
        "/api/health", "/.well-known/oauth-protected-resource/api", "/.well-known/oauth-authorization-server",
    ])
    #expect(stub.requests().allSatisfy { $0.method == "GET" && $0.header("Authorization") == nil })
}

@Test(arguments: [0, nil] as [Int?])
func rejectsLegacyAPI(level: Int?) async throws {
    let stub = StubServer { request in
        guard request.url.path == "/api/health" else { return nil }
        return StubReply(200, level.map { #"{"apiLevel":\#($0)}"# } ?? #"{"ok":true}"#)
    }
    let error = APIError.unsupportedAPILevel(found: level)
    await #expect(throws: error) { try await stub.discover() }
    #expect(error.localizedDescription == "服务器版本过旧")
    #expect(stub.requests().map(\.url.path) == ["/api/health"])
}

@Test(arguments: [
    "http://obi.example.test", "https://obi.example.test/root", "https://obi.example.test/%2F",
    "https://obi.example.test?query", "https://obi.example.test/#", "https://person@obi.example.test",
    "https://obi.example.test:0", "http://127.0.0.1.example.test",
    "obi.example.test/path", "obi.example.test?query", "user@obi.example.test", "obi.example.test:65536",
    "obi.example.test:", "obi.example.test#frag", "//obi.example.test", "ftp://obi.example.test", "",
])
func rejectsNonOriginInput(address: String) async {
    let stub = StubServer()
    await #expect(throws: APIError.invalidServerAddress) {
        try await ServerDiscovery(session: stub.session).discover(address)
    }
    #expect(stub.requests().isEmpty)
}

@Test func discoversBareDomainOverHTTPS() async throws {
    let stub = StubServer()
    let domain = String(stub.origin.dropFirst("https://".count))
    let server = try await ServerDiscovery(session: stub.session).discover(" " + domain.uppercased() + "/ ")
    #expect(server.origin.absoluteString == stub.origin)
    #expect(stub.requests().count == 3)
    #expect(stub.requests().allSatisfy { $0.url.scheme == "https" })
    #expect(try ServerDiscovery.normalize("obi.example.test:8443").absoluteString == "https://obi.example.test:8443")
}

@Test func normalizesRootAndAllowsLoopbackHTTP() throws {
    #expect(try ServerDiscovery.normalize(" HTTPS://OBI.EXAMPLE.TEST:8443/ ").absoluteString
        == "https://obi.example.test:8443")
    #expect(try ServerDiscovery.normalize("http://127.0.0.1:8791/").absoluteString == "http://127.0.0.1:8791")
    #expect(try ServerDiscovery.normalize("http://localhost/").absoluteString == "http://localhost")
}

@Test func rejectsDifferentOriginTokenEndpoint() async {
    let stub = StubServer { request in
        guard request.url.path == "/.well-known/oauth-authorization-server" else { return nil }
        let origin = "https://" + (request.url.host ?? "")
        return StubReply(200, """
            {"issuer":"\(origin)","authorization_endpoint":"\(origin)/oauth/authorize",
            "token_endpoint":"https://other.example.test/oauth/token",
            "registration_endpoint":"\(origin)/oauth/register","revocation_endpoint":"\(origin)/oauth/revoke"}
            """)
    }
    await #expect(throws: APIError.invalidMetadata) { try await stub.discover() }
}
