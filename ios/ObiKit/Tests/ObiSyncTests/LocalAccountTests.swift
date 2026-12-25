// 不连服务器记账、连接后合并、退出时留在本机、再次连接，走完整条路。服务器一侧用另一份账本按真实规则回答。
import Foundation
import ObiCore
import ObiLocal
import ObiNetwork
@testable import ObiSync
import Synchronization
import Testing

/// 用本机账本的规则充当服务器，编号与时间同样由请求头推导。
private final class LedgerServer: Sendable {
    let ledger: LocalLedger
    let stub: StubServer
    let offline: Offline

    final class Offline: Sendable {
        let paths = Mutex<Set<String>>([])
        func set(_ value: Set<String>) { paths.withLock { $0 = value } }
    }

    init(_ directory: URL) throws {
        let ledger = try LocalLedger(directory: directory), offline = Offline()
        self.ledger = ledger
        self.offline = offline
        stub = StubServer { request in
            if request.url.path == "/api/health" { return StubReply(200, #"{"ok":true,"apiLevel":2}"#) }
            if request.url.path == "/oauth/revoke" { return StubReply(200, "{}") }
            guard request.url.path.hasPrefix("/api/") else { return nil }
            if offline.paths.withLock({ $0.contains(request.url.path) }) { throw URLError(.notConnectedToInternet) }
            let reply = try LedgerServer.answer(ledger, request)
            return StubReply(reply.statusCode, String(decoding: reply.body, as: UTF8.self), headers: reply.headers)
        }
    }

    private static func answer(_ ledger: LocalLedger, _ request: StubRequest) throws -> APIResponse {
        var call = URLRequest(url: request.url)
        call.httpMethod = request.method
        call.httpBody = request.body
        for (name, value) in request.headers where name.lowercased() != "if-none-match" { call.setValue(value, forHTTPHeaderField: name) }
        let result = Mutex<Result<APIResponse, any Error>?>(nil), ready = DispatchSemaphore(value: 0), prepared = call
        Task.detached {
            do {
                let reply = try await ledger.respond(to: prepared)
                result.withLock { $0 = .success(reply) }
            } catch { result.withLock { $0 = .failure(error) } }
            ready.signal()
        }
        ready.wait()
        return try result.withLock { try $0!.get() }
    }

    /// 别的设备或 MCP 在服务器上直接改动。
    @discardableResult
    func write(_ path: String, _ body: String) async throws -> JSONValue {
        let api = APIClient(local: ledger, origin: LocalLedger.origin)
        return try await JSONValue(data: api.post(path, body: Data(body.utf8), idempotencyKey: UUID().uuidString.lowercased()).body)
    }

    func state() async throws -> JSONValue {
        try await JSONValue(data: APIClient(local: ledger, origin: LocalLedger.origin).get(syncPath).body)
    }
}

private func album(_ title: String) -> String {
    #"{"title":"\#(title)","artist":"示例艺人","version":"Jewel Case","obi":"无侧标","price":"100","currency":"CNY","date":"2026-12-01","location":"示例店","releaseInfo":{"country":"CN","format":"CD","manualRelease":"1"}}"#
}

private func order(_ revision: Int, _ title: String, customer: String = "示例客户") -> String {
    #"{"action":"new_order","expectedRevision":\#(revision),"customer":{"name":"\#(customer)"},"order":{},"items":[{"title":"\#(title)","artist":""}]}"#
}

@MainActor private func write(_ model: LedgerModel, _ path: String, _ body: String) async throws {
    try await model.enqueue(path: path, body: Data(body.utf8), summary: "测试")
    await model.refresh()
    #expect(model.phase == .idle)
}

private func titles(_ rows: [JSONValue]?) -> [String] { (rows ?? []).compactMap { $0["title"]?.stringValue } }
private func reservations(_ settings: JSONValue?) -> JSONValue? { settings?["reservations-v1"] }

@MainActor @Test func localLedgerWorksWithoutServerAndMergesOnSignIn() async throws {
    let phone = TestDirectory(), host = TestDirectory()
    defer { phone.cleanUp(); host.cleanUp() }
    let server = try LedgerServer(host.url), session = phone.session(server.stub)
    try await server.write("/api/records", album("服务器已有"))
    try await server.write("/api/reservations", order(0, "服务器委托"))

    let model = try await session.startLocal()
    #expect(model.isLocal && !model.isLocalSample && model.apiClient != nil && model.phase == .idle)
    try await write(model, "/api/records", album("离线新增"))
    let id = try #require(model.snapshot.records.first?["id"]?.stringValue)
    try await write(model, "/api/records/metadata", #"{"id":"\#(id)","revision":1,"note":"离线备注"}"#)
    // 与服务器上的客户同名，合并后要落到那位名下，后续操作的客户编号也要跟着换。
    try await write(model, "/api/reservations", order(0, "离线委托"))
    let person = try #require(reservations(model.snapshot.settings)?["people"]?[0])
    let item = try #require(person["orders"]?[0]?["items"]?[0]?["id"]?.stringValue), customer = try #require(person["id"]?.stringValue)
    try await write(model, "/api/reservations",
                    #"{"action":"found","expectedRevision":1,"personId":"\#(customer)","itemId":"\#(item)","recordId":"\#(id)"}"#)
    #expect(server.stub.requests().isEmpty)

    let reopened = try #require(phone.session(server.stub).restore())
    #expect(reopened.isLocal && titles(reopened.snapshot.records) == ["离线新增"])

    let online = try await session.signIn(address: server.stub.origin, web: StubWeb())
    await online.refresh()
    #expect(online === model && !online.isLocal && online.phase == .idle && online.pending.isEmpty && online.mergeRemaining == 0)
    #expect(titles(online.snapshot.records) == ["服务器已有", "离线新增"])
    let merged = online.snapshot.records.first { $0["id"]?.stringValue == id }
    #expect(merged?["revision"]?.intValue == 2 && merged?["note"]?.stringValue == "离线备注")
    let people = reservations(online.snapshot.settings)?["people"]?.arrayValues ?? []
    #expect(people.count == 1 && people[0]["orders"]?.arrayValues?.count == 2)
    #expect(people[0]["orders"]?[1]?["items"]?[0]?["recordId"]?.stringValue == id)
    #expect(!FileManager.default.fileExists(atPath: phone.url.appending(path: "local-ledger").path))
    #expect(server.stub.requests(to: "/api/records").allSatisfy { $0.header("Operation-Time") != nil })
}

@MainActor @Test func keepingTheLedgerMergesOnlyLaterChanges() async throws {
    let phone = TestDirectory(), host = TestDirectory()
    defer { phone.cleanUp(); host.cleanUp() }
    let server = try LedgerServer(host.url), session = phone.session(server.stub)
    let first = try await server.write("/api/records", album("甲"))["ids"]?[0]?.stringValue ?? ""
    let second = try await server.write("/api/records", album("乙"))["ids"]?[0]?.stringValue ?? ""
    try await server.write("/api/album-favorites", #"{"recordId":"\#(second)","liked":true}"#)
    let model = try await session.signIn(address: server.stub.origin, web: StubWeb())
    await model.refresh()

    let report = try await session.prepareCopy(of: model, cached: { _, _ in nil }, progress: { _, _ in })
    #expect(report == .init(missingImages: 0, hasFavorites: true))
    try await session.keepLocal(model)
    await model.refresh()
    #expect(model.isLocal && model.phase == .idle && titles(model.snapshot.records) == ["甲", "乙"])
    let liked = try await JSONValue(data: #require(model.apiClient).get("/api/album-favorites").body)
    #expect(liked["favorites"]?[second]?.boolValue == true)

    // 断开期间两边都改了甲，只有手机改了乙。
    try await write(model, "/api/records/metadata", #"{"id":"\#(first)","revision":1,"note":"手机"}"#)
    try await write(model, "/api/records/metadata", #"{"id":"\#(first)","revision":2,"note":"手机再改"}"#)
    try await write(model, "/api/records/metadata", #"{"id":"\#(second)","revision":1,"note":"手机"}"#)
    try await write(model, "/api/records", album("丙"))
    try await server.write("/api/records/metadata", #"{"id":"\#(first)","revision":1,"note":"服务器"}"#)

    _ = try await session.signIn(address: server.stub.origin, web: StubWeb())
    await model.refresh()
    let notes = Dictionary(uniqueKeysWithValues: model.snapshot.records.map { ($0["title"]!.stringValue!, $0["note"]!.stringValue!) })
    #expect(notes == ["甲": "服务器", "乙": "手机", "丙": ""])
    #expect(model.pending.count == 2 && model.pending.allSatisfy { if case .needsAttention(409, _) = $0.state { true } else { false } })
}

@MainActor @Test func interruptedMergeResumesAndCanReturnToThePhone() async throws {
    let phone = TestDirectory(), host = TestDirectory()
    defer { phone.cleanUp(); host.cleanUp() }
    let server = try LedgerServer(host.url), session = phone.session(server.stub)
    let model = try await session.startLocal()
    try await write(model, "/api/records", album("一"))
    let id = try #require(model.snapshot.records.first?["id"]?.stringValue)
    try await write(model, "/api/bulk", #"{"action":"delete","ids":["\#(id)"]}"#)
    try await write(model, "/api/records", album("二"))

    server.offline.set(["/api/bulk"])
    _ = try await session.signIn(address: server.stub.origin, web: StubWeb())
    await model.refresh()
    #expect(model.phase == .offline && model.mergeRemaining == 2)
    #expect(titles(model.snapshot.records) == ["一", "二"])

    _ = try await session.prepareCopy(of: model, cached: { _, _ in nil }, progress: { _, _ in })
    try await session.keepLocal(model)
    await model.refresh()
    #expect(model.isLocal && model.phase == .idle && model.mergeRemaining == 0 && titles(model.snapshot.records) == ["一", "二"])

    server.offline.set([])
    _ = try await session.signIn(address: server.stub.origin, web: StubWeb())
    await model.refresh()
    #expect(model.phase == .idle && model.pending.isEmpty)
    let rows = try await server.state()["put"]?["records"]?.arrayValues
    #expect(titles(rows) == ["一", "二"] && rows?[0]["status"]?.stringValue == "trash")
}

@MainActor @Test func localLedgerRefusesOldServersAndOtherSources() async throws {
    let phone = TestDirectory(), host = TestDirectory(), other = TestDirectory()
    defer { phone.cleanUp(); host.cleanUp(); other.cleanUp() }
    let old = StubServer(), session = phone.session(old)
    let model = try await session.startLocal()
    await #expect(throws: SignInError.self) { try await session.signIn(address: old.origin, web: StubWeb()) }
    #expect(model.isLocal)
    await session.signOut(model)
    #expect(!FileManager.default.fileExists(atPath: phone.url.appending(path: "local-ledger").path))
    #expect(session.restore() == nil)

    let server = try LedgerServer(host.url), kept = other.session(server.stub)
    let online = try await kept.signIn(address: server.stub.origin, web: StubWeb())
    await online.refresh()
    _ = try await kept.prepareCopy(of: online, cached: { _, _ in nil }, progress: { _, _ in })
    try await kept.keepLocal(online)
    await #expect(throws: SignInError.self) { try await kept.signIn(address: old.origin, web: StubWeb()) }
    #expect(online.isLocal)
}
