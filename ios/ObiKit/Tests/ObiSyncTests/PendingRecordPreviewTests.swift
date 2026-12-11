// 覆盖新增队列预览、正文过滤和队列状态原样读取。
import Foundation
import ObiCore
import ObiSync
import Testing

@MainActor @Test func previewsOnlyDecodableNewRecordsInQueueOrder() throws {
    let body = #"""
        {"title":"示例专辑","artist":"示例艺人","status":"overseas","photos":["a","b"],
        "releaseInfo":{"catalogNumber":"EX-101","pendingRelease":"1"}}
        """#
    func item(_ body: String, path: String = "/api/records", state: PendingState = .waiting) -> PendingOperation {
        .init(path: path, body: Data(body.utf8), summary: "示例", state: state)
    }
    let first = item(body)
    let second = item(#"{"title":"数字参考","releaseInfo":{"catalogKind":"digital"}}"#,
                      state: .needsAttention(status: 400, message: "请核对"))
    let model = LedgerModel(preview: LedgerSnapshot(), pending: [
        first, item("["), item(#"{"title":"编辑","id":null}"#),
        item(body, path: "/api/records/metadata"), item(#"{"title":1}"#), second,
    ])
    let previews = model.pendingNewRecords
    #expect(previews.map(\.id) == [first.id, second.id])
    let preview = try #require(previews.first)
    #expect(preview.title == "示例专辑")
    #expect(preview.artist == "示例艺人")
    #expect(preview.catalogNumber == "EX-101")
    #expect(preview.status == "overseas")
    #expect(preview.photoCount == 2)
    #expect(preview.pendingRelease)
    #expect(preview.state == .waiting)
    #expect(previews.last?.state == second.state)
    #expect(previews.last?.pendingRelease == true)
}
