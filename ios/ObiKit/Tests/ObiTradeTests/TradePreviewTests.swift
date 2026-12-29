// 验证网页 SaleForm/SaleCostsForm 在线展示公式以及 GET /api/rate 的隔离网络调用。
import Foundation
import ObiCore
import ObiNetwork
import ObiTrade
import Synchronization
import Testing

@Test @MainActor func salePreviewUsesDecimalQuoteAndHidesOfflineAmounts() throws {
    let fixture = try TradeFixture()
    let snapshot = try fixture.snapshot()
    let id = try fixture.id("meddle")
    let copy = try #require(snapshot.records.map(Record.init).first { $0.id == id })
    let quote = try #require(TradeRateQuote(fixture.quote))
    let model = SaleFormModel(records: [copy], snapshot: snapshot, lastChannel: "メルカリ", today: "2026-12-04")
    #expect(model.quoteDate(isOnline: true) == nil)
    model.setPrice("1001", for: id)
    model.setFee("108", for: .fees)
    model.setFee("205", for: .postage)
    model.setFee("25", for: .packing)
    #expect(model.preview(isOnline: true)?.net == nil)
    #expect(model.quoteDate(isOnline: true) == "2026-12-04")
    #expect(model.preview(isOnline: false, quote: quote) == nil)
    #expect(model.quoteDate(isOnline: false) == nil)
    #expect(try model.save().path == "/api/sales")
    let preview = try #require(model.preview(isOnline: true, quote: quote))
    #expect(preview.gross == decimal("47.047"))
    #expect(preview.net == decimal("31.161"))
    #expect(preview.profit == decimal("-10.20"))
    model.draft.date = "2026-12-05"
    #expect(model.preview(isOnline: true, quote: quote)?.net == nil)
    model.selectChannel("私人")
    #expect(model.preview(isOnline: true)?.net == 771)
    #expect(model.preview(isOnline: false) == nil)
    model.selectChannel("メルカリ")
    model.setPrice("0", for: id)
    model.draft.costs = SaleFees()
    #expect(model.quoteDate(isOnline: true) == nil)
    #expect(model.preview(isOnline: true)?.net == 0)

    let unknownID = try fixture.id("minecraft")
    let unknown = try #require(snapshot.records.map(Record.init).first { $0.id == unknownID })
    let bundle = SaleFormModel(records: [copy, unknown], snapshot: snapshot, today: "2026-12-04")
    bundle.setPrice("100", for: id)
    bundle.setPrice("110", for: unknownID)
    #expect(bundle.preview(isOnline: true)?.net == 210)
    #expect(bundle.preview(isOnline: true)?.profit == nil)
    #expect(bundle.preview(isOnline: true)?.hasUnknownCosts == true)
    bundle.selectChannel("メルカリ")
    bundle.setPrice("110.5", for: unknownID)
    #expect(bundle.draft.prices[unknownID] == "110")
}

@Test @MainActor func changingFeesUsesFrozenOrMatchingRateAndServerCnyForUnchangedAmounts() throws {
    let fixture = try TradeFixture()
    let snapshot = try fixture.snapshot()
    let sale = try fixture.sale(after: "bundle-prices")
    let quote = try #require(TradeRateQuote(fixture.quote))
    let frozen = SaleCostsModel(sale: sale)
    #expect(frozen.quoteDate(isOnline: true) == nil)
    #expect(frozen.preview(in: snapshot, isOnline: true)?.net == decimal("35.87"))
    frozen.setFee("120", for: .fees)
    #expect(frozen.quoteDate(isOnline: true) == nil)
    #expect(frozen.preview(in: snapshot, isOnline: true)?.net == decimal("35.35"))
    #expect(frozen.preview(in: snapshot, isOnline: false, quote: quote) == nil)
    #expect(frozen.preview(in: snapshot, isOnline: true)?.profit == nil)

    let unfrozen = SaleCostsModel(sale: Sale(replacing(sale.json, field: "rateQuote", with: .null)))
    #expect(unfrozen.quoteDate(isOnline: true) == nil)
    unfrozen.setFee("120", for: .fees)
    #expect(unfrozen.quoteDate(isOnline: true) == "2026-12-04")
    #expect(unfrozen.quoteDate(isOnline: false) == nil)
    #expect(unfrozen.preview(in: snapshot, isOnline: true)?.net == nil)
    #expect(unfrozen.preview(in: snapshot, isOnline: true, quote: quote)?.net == decimal("35.35"))
    #expect(try unfrozen.save().path == "/api/sale-update")
    unfrozen.setFee("0", for: .fees)
    #expect(unfrozen.preview(in: snapshot, isOnline: true)?.net == nil)
    #expect(unfrozen.preview(in: snapshot, isOnline: true, quote: quote)?.net == decimal("40.99"))
}

@Test func rateClientUsesAuthorizedDateQueryAndDropsMismatchedAndOfflineResults() async throws {
    let fixture = try TradeFixture()
    let expected = try #require(fixture.quote).encoded()
    let origin = "https://obi-trade-rate.example.test"
    let server = try JSONDecoder().decode(DiscoveredServer.self, from: Data("""
        {"origin":"\(origin)","apiLevel":1,"resource":"\(origin)/api",
        "authorizationEndpoint":"\(origin)/oauth/authorize","tokenEndpoint":"\(origin)/oauth/token",
        "registrationEndpoint":"\(origin)/oauth/register","revocationEndpoint":"\(origin)/oauth/revoke"}
        """.utf8))
    let store = InMemoryTokenStore()
    store.save(.init(accessToken: "trade-test-token", refreshToken: nil,
                     expiresAt: Date().addingTimeInterval(600), clientID: "trade-test-client"), for: server.origin)
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [TradeRateURLProtocol.self]
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }
    TradeRateURLProtocol.state.withLock { $0 = .init(response: expected, requests: []) }
    let provider = TokenProvider(server: server, store: store, session: session)
    let client = TradeRateClient(client: APIClient(tokenProvider: provider, session: session))
    #expect(await client.quote(for: "2026-12-04", isOnline: false) == nil)
    #expect(await client.quote(for: "bad-date", isOnline: true) == nil)
    #expect(TradeRateURLProtocol.state.withLock { $0.requests.count } == 0)
    let quote = await client.quote(for: "2026-12-04", isOnline: true)
    #expect(quote?.rate?.decimal == decimal("4.70"))
    #expect(quote?.label == "100 円 = ¥4.70")
    #expect(await client.quote(for: "2026-12-05", isOnline: true) == nil)
    #expect(await client.quote(for: "2026-12-06", isOnline: true) == nil)
    let requested = TradeRateURLProtocol.state.withLock { $0.requests }
    #expect(requested.map { $0.url?.absoluteString } == [
        origin + "/api/rate?date=2026-12-04", origin + "/api/rate?date=2026-12-05",
        origin + "/api/rate?date=2026-12-06",
    ])
    #expect(requested.allSatisfy {
        $0.httpMethod == "GET" && $0.value(forHTTPHeaderField: "Authorization") == "Bearer trade-test-token"
    })
    let next = replacing(try #require(fixture.quote), field: "requestedDate", with: .string("2026-12-05"))
    #expect(TradeRateQuote(next)?.label == "\(LedgerDate.day("2026-12-04"))报价 · 100 円 = ¥4.70")
    #expect(TradeRateQuote(replacing(next, field: "status", with: .string("future")))?.label == "未来汇率未知")
    #expect(TradeRateQuote(replacing(next, field: "rate", with: .null))?.label == "暂无可靠汇率")
}

private final class TradeRateURLProtocol: URLProtocol, @unchecked Sendable {
    struct State {
        var response = Data()
        var requests: [URLRequest] = []
    }
    static let state = Mutex(State())

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = Self.state.withLock { state in
            state.requests.append(request)
            return state.response
        }
        guard let url = request.url, url.query != "date=2026-12-06",
              let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: response)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
