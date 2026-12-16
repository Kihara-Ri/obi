// 从固定样本条码与库存检索用的 UPC/EAN 样例核对命中、历史和空价边界。
import ObiCore
import ObiReserve
import Testing
@testable import Obi

@Test func storeBarcodeKeysAndHistory() {
    #expect(StoreCheck.key("０１２３ ４５６７８９０１２") == "0123456789012")
    #expect(StoreCheck.key("123456789012") == "0123456789012")
    #expect(StoreCheck.key("0123456789013") == nil)
    #expect(StoreCheck.key("ABC123456789012") == nil)
    #expect(StoreCheck.key("00123456789012") != StoreCheck.key("0123456789012"))
    var history = StoreHistory()
    for code in ["123456789012", "2001000000012", "unknown", "0123456789012"] { history.visit(code) }
    #expect(history.codes == ["0123456789012", "2001000000012"])
}

@Test func storeChecksAllMatchingCopiesWithoutConfusingSoldOrTrash() throws {
    let rows = try [
        testRecord(#"{"id":"1","status":"sold","releaseInfo":{"barcode":"123456789012"}}"#),
        testRecord(#"{"id":"2","status":"transit","releaseInfo":{"barcodes":["0123456789012"]}}"#),
        testRecord(#"{"id":"3","status":"trash","releaseInfo":{"barcode":"123456789012"}}"#)
    ]
    let result = try #require(StoreCheck("123456789012", records: rows.map(\.json), targets: []))
    #expect(result.finding == .owned)
    #expect(result.copies.count == 2)
    #expect(StoreCheck.price(rows[0]) == nil)
    #expect(StoreCheck("123456789012", records: [rows[0].json], targets: [])?.finding == .history)
    #expect(StoreCheck("123456789012", records: [rows[2].json], targets: [])?.finding == .missing)
    #expect(StoreCheck("1234", records: rows.map(\.json), targets: []) == nil)
}

@Test func storeSuggestionsRequireAMatchedCopyAndCompatibleArtist() throws {
    let row = try testRecord(#"{"id":"a","title":"Café at Night","artist":"北窗乐队","releaseInfo":{"barcode":"0123456789012"}}"#)
    let item = try #require(ReserveItem(testRecord(#"{"id":"a","status":"wanted","title":"Café at Night","artist":"北窗乐队"}"#).json))
    let other = try #require(ReserveItem(testRecord(#"{"id":"b","status":"wanted","title":"Café at Night","artist":"Blue Band"}"#).json))
    let targets = [ReserveTarget(mine: item), ReserveTarget(mine: other)]
    #expect(StoreCheck("123456789012", records: [row.json], targets: targets)?.leads == [targets[0]])
    #expect(StoreCheck("2001000000012", records: [row.json], targets: targets)?.leads.isEmpty == true)
}

@Test func storeKeyboardCommitKeepsTheFirstResultAndValidationError() throws {
    let key = "2001000000012"
    let hit = try #require(StoreCheck(key, records: [], targets: []))
    var submission = StoreSubmission(key, result: hit)
    submission.edited(key)
    submission.edited("2001-000000012")
    #expect(submission.result == hit)
    submission.edited("2001000000013")
    #expect(submission.result == nil)
    submission = StoreSubmission("123", result: nil)
    submission.edited("123")
    #expect(submission.error?.isEmpty == false)
    submission.edited("")
    #expect(submission.error == nil)
}
