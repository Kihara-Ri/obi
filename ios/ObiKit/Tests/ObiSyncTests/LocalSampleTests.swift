// 离线验收样本和正式登录使用不同目录。恢复样本时不创建网络客户端。
import Foundation
import ObiNetwork
@testable import ObiSync
import Testing

@MainActor @Test func localSampleKeepsWritesSeparateFromLogin() async throws {
    let dir = TestDirectory()
    defer { dir.cleanUp() }
    let changes = try #require(sampleChanges().first)
    let server = StubServer { request in
        if request.url.path == syncPath { return try reply(for: changes) }
        return nil
    }
    let seed = try await dir.restore(server)
    await seed.refresh()
    let sample = try #require(try await LedgerModel.openLocalSample(directory: dir.url))
    #expect(sample.isLocalSample)
    #expect(sample.apiClient == nil)
    #expect(sample.account == nil)
    #expect(sample.snapshot == seed.snapshot)
    let path = "/api/records/metadata"
    let row = try #require(sample.snapshot.records.first)
    let body = try JSONSerialization.data(withJSONObject: [
        "id": try #require(row["id"]?.stringValue), "note": "样本",
        "revision": try #require(row["revision"]?.intValue),
    ] as [String: Any])
    try await sample.enqueue(path: path, body: body, summary: "修改备注")
    await sample.refresh()
    #expect(sample.phase == .offline)
    let restored = try #require(try await LedgerModel.openLocalSample(directory: dir.url))
    #expect(restored.pending.map(\.body) == [body])
    let other = TestDirectory()
    defer { other.cleanUp() }
    let online = try await other.restore(server)
    #expect(!online.isLocalSample)
    #expect(online.pending.isEmpty)
    #expect(server.requests(to: path).isEmpty)
}
