// 用服务器真实路由录下的操作逐步核对本机账本：回执、拒绝文案、派生状态与编号都要一致。
import Foundation
import ObiCore
import ObiNetwork
import Synchronization
import Testing
@testable import ObiLocal

final class TestClock: Sendable {
    private let seconds: Mutex<Int>
    init(_ seconds: Int) { self.seconds = Mutex(seconds) }
    func set(_ value: Int) { seconds.withLock { $0 = value } }
    var clock: LocalClock {
        LocalClock(now: { Date(timeIntervalSince1970: TimeInterval(self.seconds.withLock { $0 })) }, zone: .gmt)
    }
}

func temporaryFolder() -> URL { FileManager.default.temporaryDirectory.appending(path: "obi-local-" + UUID().uuidString) }

func fixture() throws -> JSONValue {
    let url = try #require(Bundle.module.url(forResource: "operations", withExtension: "json", subdirectory: "Fixtures"))
    return expanded(try JSONValue(data: Data(contentsOf: url)))
}

/// 样例只写与上一步不同的部分，没变的行只留编号。这里还原成每步完整的账本。
private func expanded(_ data: JSONValue) -> JSONValue {
    var tables: [String: JSONValue] = [:]
    let steps = data["steps"]!.arrayValues!.map { step -> JSONValue in
        for member in step["state"]!.objectMembers! {
            guard ["records", "sales", "shipments"].contains(member.key) else { tables[member.key] = member.value; continue }
            let known = tables[member.key]?.arrayValues ?? []
            tables[member.key] = .array(member.value.arrayValues!.map { row in
                row.stringValue.map { id in known.first { $0["id"]?.stringValue == id }! } ?? row
            })
        }
        return replacing("state", in: step, with: .object(tables.map { JSONMember($0.key, $0.value) }))
    }
    return replacing("steps", in: data, with: .array(steps))
}

private func replacing(_ key: String, in object: JSONValue, with value: JSONValue) -> JSONValue {
    .object(object.objectMembers!.map { $0.key == key ? JSONMember(key, value) : $0 })
}

func request(_ path: String, body: String? = nil, key: String? = nil) -> URLRequest {
    var request = URLRequest(url: URL(string: "obi-local://ledger" + path)!)
    request.httpMethod = body == nil ? "GET" : "POST"
    request.httpBody = body.map { Data($0.utf8) }
    request.setValue(key, forHTTPHeaderField: "Idempotency-Key")
    return request
}

func ledger(_ data: JSONValue, clock: TestClock, folder: URL = temporaryFolder()) throws -> LocalLedger {
    let rates = Dictionary(uniqueKeysWithValues: data["rates"]!.objectMembers!.map { ($0.key, $0.value.stringValue!) })
    return try LocalLedger(directory: folder, clock: clock.clock) { start, end in rates.filter { start <= $0.key && $0.key <= end } }
}

/// 逐层比较，忽略对象成员顺序，返回第一处不同的位置。
func difference(_ local: JSONValue?, _ server: JSONValue?, at path: String = "") -> String? {
    if case .object(let left) = local, case .object(let right) = server {
        for key in Set(left.map(\.key)).union(right.map(\.key)).sorted() {
            // 汇率核对时间、随机专辑编号与照片切换时机不属于账本规则。
            if ["checkedAt", "valueCheckedAt", "checkedOn", "albumId"].contains(key) { continue }
            if let found = difference(local?[key], server?[key], at: path + "." + key) { return found }
        }
        return nil
    }
    if let left = local?.arrayValues, let right = server?.arrayValues, left.count == right.count {
        return zip(left, right).enumerated().lazy.compactMap { difference($1.0, $1.1, at: path + "[\($0)]") }.first
    }
    if let left = local?.stringValue, let right = server?.stringValue, path.hasSuffix(".data"),
       let a = try? JSONValue(data: Data(left.utf8)), let b = try? JSONValue(data: Data(right.utf8)) {
        return difference(a, b, at: path)
    }
    return local == server ? nil : "\(path) 本机 \(String(describing: local)) 服务器 \(String(describing: server))"
}

@Test func localLedgerMatchesServer() async throws {
    let data = try fixture(), clock = TestClock(0), ledger = try ledger(data, clock: clock)
    for (index, step) in data["steps"]!.arrayValues!.enumerated() {
        clock.set(step["at"]!.intValue!)
        let path = step["path"]!.stringValue!, name = "第 \(index + 1) 步 \(path) \(step["body"]!.stringValue!.prefix(160))"
        let call = request(path, body: step["body"]!.stringValue!, key: step["key"]!.stringValue!)
        let response = try await ledger.respond(to: call)
        #expect(response.statusCode == step["status"]!.intValue!, "\(name) \(String(decoding: response.body, as: UTF8.self))")
        var reply = try JSONValue(data: response.body), expected = step["reply"]!
        if path == "/api/album-favorites" { reply = reply["favorites"]!; expected = expected["favorites"]! }
        if let found = difference(reply, expected) { Issue.record("\(name) 回执\(found)") }

        let state = try JSONValue(data: await ledger.respond(to: request("/api/sync/changes")).body)
        for table in ["records", "sales", "shipments"] {
            if let found = difference(state["put"]![table], step["state"]![table]) { Issue.record("\(name) \(table)\(found)") }
        }
        for key in ["settings", "modules"] {
            if let found = difference(state[key], step["state"]![key]) { Issue.record("\(name) \(key)\(found)") }
        }
        let audit = JSONValue.array(Array(state["audit"]!.arrayValues!.suffix(3)))
        if let found = difference(audit, step["state"]!["audit"]) { Issue.record("\(name) audit\(found)") }
        let needed = "neededDates"
        if let found = difference(state["rateService"]?[needed], step["state"]!["rateService"]?[needed]) { Issue.record("\(name) 待取汇率\(found)") }
        let favorites = try JSONValue(data: await ledger.respond(to: request("/api/album-favorites")).body)
        if let found = difference(favorites["favorites"], step["favorites"]) { Issue.record("\(name) 喜欢\(found)") }

        let repeated = try await ledger.respond(to: call)
        if response.statusCode == 200 { #expect(repeated.body == response.body, "\(name) 重发应返回原回执") }
    }
}
