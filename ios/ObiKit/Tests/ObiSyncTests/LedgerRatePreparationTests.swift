// 用假 HTTP 和可推进的时钟验证账本同步后的汇率准备与重试。
import Foundation
import ObiCore
@testable import ObiSync
import Synchronization
import Testing

private let preparePath = "/api/rates/prepare"
private let purchaseDay = "2026-11-10"

@MainActor @Test(arguments: [false, true])
func preparesRatesAfterSendingAndPullsTheServerCost(queuedBeforeRestore: Bool) async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let prepared = Mutex(false)
    let server = StubServer { request in
        switch request.url.path {
        case "/api/records": return StubReply()
        case preparePath:
            prepared.withLock { $0 = true }
            return StubReply(200, #"{"quotes":[]}"#)
        case syncPath:
            let ready = prepared.withLock { $0 }
            return rateChanges(request, dates: ready ? [] : [purchaseDay], cost: ready ? "70.80" : nil)
        default: return nil
        }
    }
    let item = queued()
    let model = try await dir.restore(server, pending: queuedBeforeRestore ? [item] : [])
    if !queuedBeforeRestore {
        try await model.enqueue(path: item.path, body: item.body, summary: item.summary)
    }
    await model.refresh()
    try await rateEventually { model.snapshot.records.first?["cost"]?.stringValue == "70.80" }

    let relevant = server.requests().filter { [item.path, syncPath, preparePath].contains($0.url.path) }
    #expect(relevant.map(\.url.path) == [item.path, syncPath, preparePath, syncPath])
    #expect(relevant.first?.header("Idempotency-Key") != nil)
    let prepare = try #require(server.requests(to: preparePath).first)
    #expect(prepare.method == "POST")
    #expect(prepare.header("Authorization") == "Bearer stub-access")
    #expect(prepare.header("Idempotency-Key") == nil)
    let body = try JSONValue(data: #require(prepare.body))
    #expect(body == .object([.init("dates", .array([.string(purchaseDay)]))]))
    #expect(model.phase == .idle)
    #expect(model.pending.isEmpty)
    #expect(try dir.read(LedgerSnapshot.self, "snapshot.json") == model.snapshot)
}

@MainActor @Test func repeatsUnchangedDatesOnlyAfterTheThrottleWindow() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let clock = RateTestClock()
    let server = StubServer { request in
        switch request.url.path {
        case preparePath: return StubReply()
        case syncPath: return rateChanges(request, dates: [purchaseDay])
        default: return nil
        }
    }
    let model = try await dir.restore(server)
    defer { model.setRatePreparationActive(false) }
    model.ratePreparation.timing = clock.timing
    await model.refresh()
    try await rateEventually { clock.deadlineReached(300.1) }
    #expect(server.requests(to: preparePath).count == 1)
    #expect(server.requests(to: syncPath).count == 2)

    clock.advance(to: 299)
    await model.refresh()
    #expect(server.requests(to: preparePath).count == 1)

    clock.advance(to: 300.1)
    try await rateEventually { server.requests(to: preparePath).count == 2 }
}

@MainActor @Test func preparationNetworkFailureIsQuietAndRetriesAfterFiveMinutes() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let clock = RateTestClock()
    let attempts = Mutex(0)
    let server = StubServer { request in
        switch request.url.path {
        case preparePath:
            if attempts.withLock({ $0 += 1; return $0 }) == 1 { throw URLError(.cannotConnectToHost) }
            return StubReply()
        case syncPath: return rateChanges(request, dates: [purchaseDay])
        default: return nil
        }
    }
    let model = try await dir.restore(server)
    defer { model.setRatePreparationActive(false) }
    model.ratePreparation.timing = clock.timing
    await model.refresh()
    try await rateEventually { clock.deadlineReached(300.1) }
    #expect(model.phase == .idle)
    #expect(server.requests(to: syncPath).count == 1)

    clock.advance(to: 300)
    await model.refresh()
    #expect(server.requests(to: preparePath).count == 1)

    clock.advance(to: 300.1)
    try await rateEventually { server.requests(to: syncPath).count == 4 }
    #expect(server.requests(to: preparePath).count == 2)
    #expect(model.phase == .idle)
}

@MainActor @Test func serverRetryAtPullsAgainEvenWithoutMissingDates() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let clock = RateTestClock()
    let retryAt = clock.now.timeIntervalSince1970 + 20
    let server = StubServer { request in
        guard request.url.path == syncPath else { return nil }
        return rateChanges(request, dates: [], retryAt: request.since == nil ? retryAt : nil)
    }
    let model = try await dir.restore(server)
    model.ratePreparation.timing = clock.timing
    await model.refresh()
    try await rateEventually { clock.deadlineReached(20.1) }
    clock.advance(to: 20.1)
    try await rateEventually { model.snapshot.cursor == "epoch:2:ready" }
    #expect(server.requests(to: syncPath).count == 2)
    #expect(server.requests(to: preparePath).isEmpty)
}

@MainActor @Test func ordinarySnapshotDoesNotStartRateWork() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let clock = RateTestClock()
    let server = StubServer { $0.url.path == syncPath ? emptyReset() : nil }
    let model = try await dir.restore(server)
    model.ratePreparation.timing = clock.timing
    await model.refresh()
    #expect(server.requests(to: syncPath).count == 1)
    #expect(server.requests(to: preparePath).isEmpty)
    #expect(clock.deadlines.isEmpty)
}

@MainActor @Test(arguments: [false, true])
func cancelsTheInFlightRequestWithoutBlockingWrites(closingAccount: Bool) async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let server = StubServer { request in
        switch request.url.path {
        case preparePath: return StubReply(untilCancelled: true)
        case "/api/records": return StubReply()
        case syncPath: return rateChanges(request, dates: [purchaseDay])
        default: return nil
        }
    }
    let model = try await dir.restore(server)
    defer { model.setRatePreparationActive(false) }
    await model.refresh()
    try await rateEventually { server.requests(to: preparePath).count == 1 }

    try await model.enqueue(path: "/api/records", body: Data("{}".utf8), summary: "样本操作")
    await model.refresh()
    #expect(model.pending.isEmpty)
    #expect(server.requests(to: "/api/records").count == 1)
    #expect(server.requests(to: preparePath).count == 1)
    #expect(server.stoppedRequests(to: preparePath) == 0)

    if closingAccount { await model.suspendRefresh(closing: true) }
    else { model.setRatePreparationActive(false) }
    try await rateEventually { server.stoppedRequests(to: preparePath) == 1 }
    #expect(server.requests(to: syncPath).count == 2)
    #expect(model.phase == .idle)
}

private func rateChanges(_ request: StubRequest, dates: [String], retryAt: TimeInterval? = nil,
                         cost: String? = nil) -> StubReply {
    let dateList = dates.map { "\"\($0)\"" }.joined(separator: ",")
    let amount = cost.map { "\"\($0)\"" } ?? "null"
    let retry = retryAt.map { String($0) } ?? "null"
    let full = request.since == nil
    return StubReply(200, """
        {"cursor":"\(full ? "epoch:1:initial" : "epoch:2:ready")","epoch":"epoch",
        "version":\(full ? 1 : 2),"reset":\(full),
        "put":{"records":[{"id":"sample-copy","currency":"JPY","cost":\(amount)}],"sales":[],"shipments":[]},
        "drop":{"records":[],"sales":[],"shipments":[]},"settings":{},"modules":{},"audit":[],"service":{},
        "rateService":{"neededDates":[\(dateList)],"retryAt":\(retry)}}
        """)
}
