import Foundation
import ObiCore
import Testing
@testable import ObiSync

/// 正文解析结果只在内存里：图片缩短、落盘格式和相等比较都不受影响。
@Test func parsedBodyDropsImagesWithoutChangingTheQueuedOperation() throws {
    let photo = "data:image/jpeg;base64," + String(repeating: "A", count: 4_000)
    let body = Data(#"{"title":"t","releaseInfo":{"cover":"\#(photo)"},"photos":["\#(photo)","\#(photo)"]}"#.utf8)
    let operation = PendingOperation(path: "/api/records", body: body, summary: "新增")

    let fields = try #require(operation.fields)
    #expect(fields["title"]?.stringValue == "t")
    #expect(fields["photos"]?.arrayValues == [.string("data:"), .string("data:")])
    #expect(fields["releaseInfo"]?["cover"]?.stringValue == "data:")
    #expect(operation.body == body)

    let saved = try JSONEncoder().encode([operation])
    let restored = try JSONDecoder().decode([PendingOperation].self, from: saved)
    #expect(restored == [operation])
    #expect(restored[0].fields == fields)
    let keys = try #require(JSONSerialization.jsonObject(with: saved) as? [[String: Any]])[0].keys
    #expect(!keys.contains("parsed"))
}

@Test func unreadableBodyHasNoFields() {
    let operation = PendingOperation(path: "/api/records", body: Data("x".utf8), summary: "坏数据")
    #expect(operation.fields == nil)
}
