// 合并到一半断网、回到本机又改了几笔，再连接时服务器期间的改动要留住（D-074）。
import Foundation
import ObiCore
@testable import ObiSync
import Testing

@MainActor @Test func resumedMergeKeepsServerEditsMadeMeanwhile() async throws {
    let phone = TestDirectory(), host = TestDirectory()
    defer { phone.cleanUp(); host.cleanUp() }
    let server = try LedgerServer(host.url), session = phone.session(server.stub)
    var sales: [String] = []
    for title in ["甲", "乙"] {
        let id = try #require(try await server.write("/api/records", #"{"title":"\#(title)","artist":"示例艺人","version":"Jewel Case","obi":"无侧标","price":"100","currency":"CNY","date":"2026-12-01","location":"示例店","releaseInfo":{"country":"CN","format":"CD","manualRelease":"1"}}"#)["ids"]?[0]?.stringValue)
        sales.append(try #require(try await server.write("/api/sales", #"{"ids":["\#(id)"],"prices":{"\#(id)":"200"},"date":"2026-12-20"}"#)["id"]?.stringValue))
    }
    let model = try await session.signIn(address: server.stub.origin, web: StubWeb())
    await model.refresh()
    func keep() async throws {
        _ = try await session.prepareCopy(of: model, cached: { _, _ in nil }, progress: { _, _ in })
        try await session.keepLocal(model)
        await model.refresh()
        try #require(model.isLocal && model.phase == .idle)
    }
    func edit(_ path: String, _ body: String) async throws {
        try await model.enqueue(path: path, body: Data(body.utf8), summary: "测试")
        await model.refresh()
        try #require(model.phase == .idle)
    }
    try await keep()
    try await edit("/api/sale-update", #"{"id":"\#(sales[0])","postage":"10"}"#)
    try await edit("/api/modules", #"{"enabled":{"acquisition":true,"trading":true,"circulation":true,"showcase":true}}"#)

    server.offline.set(["/api/modules"])
    _ = try await session.signIn(address: server.stub.origin, web: StubWeb())
    await model.refresh()
    #expect(model.phase == .offline && model.mergeRemaining == 1)
    try await keep()
    for sale in sales { try await edit("/api/sale-update", #"{"id":"\#(sale)","postage":"30"}"#) }
    try await server.write("/api/sale-update", #"{"id":"\#(sales[1])","postage":"12"}"#)

    server.offline.set([])
    _ = try await session.signIn(address: server.stub.origin, web: StubWeb())
    await model.refresh()
    let postage = sales.map { id in model.snapshot.sales.first { $0["id"]?.stringValue == id }?["postage"]?.stringValue }
    #expect(postage == ["30.00", "12.00"])
    #expect(model.pending.count == 1 && model.mergeRemaining == 0)
}
