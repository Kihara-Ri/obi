// 核对提示从请求正文里取出的编号与封面路径。
import Foundation
@testable import ObiSync
import Testing

@Test func noticeRefsComeFromTheRequestBody() {
    let body = Data(#"{"id":"a","items":[{"recordId":"b"},{"recordId":"b","cover":"/api/cover/x"}],"ids":["c"]}"#.utf8)
    #expect(LedgerWriteNotice.refs(in: body) == ["a", "b", "/api/cover/x", "c"])
    #expect(LedgerWriteNotice.refs(in: Data("x".utf8)).isEmpty)
}

@Test func listingNoticeKeepsAlbumReferencesAndWaitsForNavigation() {
    let body = Data(#"{"mode":"list","entries":[{"id":"album-a"},{"id":"album-b"},{"id":"album-a"}]}"#.utf8)
    let notice = LedgerWriteNotice(summary: "标记上架", path: "/api/listing/details", body: body)
    #expect(notice.refs == ["album-a", "album-b"])
    #expect(notice.presentationDelay == .milliseconds(650))
    let edit = LedgerWriteNotice(summary: "编辑上架信息", path: "/api/listing/details", body: Data(#"{"mode":"edit","entries":[{"id":"album-a"}]}"#.utf8))
    #expect(edit.refs == ["album-a"])
    #expect(edit.presentationDelay == .milliseconds(120))
}
