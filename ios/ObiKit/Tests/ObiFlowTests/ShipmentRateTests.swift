// 对照 web/src/core/use-rate.ts 与 GET /api/rate 验证报价、断网和过期请求。
import Foundation
import ObiCore
import ObiFlow
import ObiNetwork
import Testing

@MainActor @Test func shipmentPreviewUsesAuthenticatedRateAndAllowsOfflineSave() async throws {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [RateFixtureProtocol.self]
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }
    let origin = try #require(URL(string: "https://obi-flow.test"))
    let endpoints = ["origin", "resource", "authorizationEndpoint", "tokenEndpoint",
                     "registrationEndpoint", "revocationEndpoint"]
    var discovery: [String: Any] = Dictionary(uniqueKeysWithValues: endpoints.map { ($0, origin.absoluteString) })
    discovery["apiLevel"] = 1
    let server = try JSONDecoder().decode(DiscoveredServer.self,
                                          from: JSONSerialization.data(withJSONObject: discovery))
    let store = InMemoryTokenStore()
    store.save(.init(accessToken: "fixture", refreshToken: nil, expiresAt: .distantFuture, clientID: "fixture"),
                   for: origin)
    let provider = TokenProvider(server: server, store: store, session: session)
    let service = ShipmentRateService(client: APIClient(tokenProvider: provider, session: session))
    let model = ShipFormModel(ids: ["sample"], draft: .init(date: "2026-09-26", cost: "1145"))

    await model.refreshRate(using: service, online: true)
    #expect(model.quote?.rate?.original == "4.70")
    #expect(model.rateLine(online: true) == "折合成本 ¥53.82 · 100 円 = ¥4.70")
    await model.refreshRate(using: service, online: false)
    #expect(model.quote == nil)
    #expect(model.rateLine(online: false) == nil)
    #expect(try model.save().summary == "打包运输")

    // 仍认为自己在线但网络请求失败时也没有报价。
    model.draft.date = "2026-09-27"
    await model.refreshRate(using: service, online: true)
    #expect(model.quote == nil)
}

@MainActor @Test func shipmentPreviewDropsOldResponseWhenDateChangesAndReturns() async throws {
    let json = try #require(FlowFixture.load()["rate"])
    let quote = try #require(ShipmentRateQuote(json))
    let gate = QuoteGate()
    let model = ShipFormModel(ids: ["sample"], draft: .init(date: quote.requestedDate, cost: "1145"))
    let service = ShipmentRateService { _ in await gate.awaitQuote() }
    let task = Task { await model.refreshRate(using: service, online: true) }
    await gate.waitUntilRequested()
    model.draft.date = "2026-09-27"
    model.draft.date = quote.requestedDate
    await gate.finish(quote)
    await task.value
    #expect(model.quote == nil)

    await model.refreshRate(using: ShipmentRateService { _ in quote }, online: true)
    #expect(model.quote == quote)
    model.draft.switchCurrency(to: .cny)
    #expect(model.quote == nil)
    #expect(model.rateDate == nil)
}

private actor QuoteGate {
    private var quote: CheckedContinuation<ShipmentRateQuote?, Never>?
    private var ready: CheckedContinuation<Void, Never>?

    func awaitQuote() async -> ShipmentRateQuote? {
        await withCheckedContinuation { continuation in
            quote = continuation
            ready?.resume()
            ready = nil
        }
    }

    func waitUntilRequested() async {
        if quote == nil { await withCheckedContinuation { ready = $0 } }
    }

    func finish(_ result: ShipmentRateQuote) {
        quote?.resume(returning: result)
        quote = nil
    }
}

private final class RateFixtureProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, url.path == "/api/rate", url.query == "date=2026-09-26",
              request.httpMethod == "GET", request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture",
              let body = try? FlowFixture.load()["rate"]?.encoded(),
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
