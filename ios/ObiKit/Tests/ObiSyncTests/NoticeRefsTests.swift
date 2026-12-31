// 核对提示从请求正文里取出的编号与封面路径。
import Foundation
@testable import ObiSync
import Testing

@Test func noticeRefsComeFromTheRequestBody() {
    let body = Data(#"{"id":"a","items":[{"recordId":"b"},{"recordId":"b","cover":"/api/cover/x"}],"ids":["c"]}"#.utf8)
    #expect(LedgerWriteNotice.refs(in: body) == ["a", "b", "/api/cover/x", "c"])
    #expect(LedgerWriteNotice.refs(in: Data("x".utf8)).isEmpty)
}
