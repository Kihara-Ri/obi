// 验证编辑上架和商品链接，与 web/src/forms/{ListingForm.tsx,detail/ManagePage.tsx} 对照。
import Foundation
import ObiCore
import ObiFlow
import Testing

@Test func listingEditUsesCapturedRevisionAndExactWireBody() throws {
    let url = try #require(Bundle.module.url(forResource: "listing-edit", withExtension: "json", subdirectory: "Fixtures"))
    let fixture = try JSONValue(data: Data(contentsOf: url))
    let before = Record(try #require(fixture["before"]))
    let after = Record(try #require(fixture["after"]))
    let draft = ListingEdit(record: after)
    #expect(draft.differs(from: before))
    #expect(!draft.differs(from: after))
    let request = try FlowPayload.editListing(record: before, draft: draft)
    #expect(request.path == fixture["path"]?.stringValue)
    #expect(String(decoding: request.body, as: UTF8.self) == fixture["bodyUTF8"]?.stringValue)
    #expect(before.listingOrder == after.listingOrder)
    #expect(ListingDetails(before).product?.app == nil)
    #expect(ListingDetails(after).product?.app?.absoluteString
        == "fleamarket://awesome_detail?id=0000000000000001&flutter=true")
    #expect(ListingDetails(after).product?.web.absoluteString == draft.url)

    let cleared = try FlowPayload.editListing(record: before, draft: ListingEdit(channel: "", url: ""))
    let entry = try JSONValue(data: cleared.body)["entries"]?.arrayValues?.first
    #expect(entry?["channel"] == .string(""))
    #expect(entry?["url"] == .string(""))
    #expect(throws: FlowValidationError.self) {
        try FlowPayload.editListing(record: before,
                                    draft: ListingEdit(channel: String(repeating: "鱼", count: 101), url: ""))
    }
}

@Test func listingLinkRequiresWebURLAndServerRecognizedItem() {
    let web = "https://example.com/item?id=123"
    #expect(ListingProductLink(web, xianyuItemID: nil)?.web.absoluteString == web)
    #expect(ListingProductLink(web, xianyuItemID: nil)?.app == nil)
    #expect(ListingProductLink(web, xianyuItemID: "12&3")?.app == nil)
    #expect(ListingProductLink("https://user@example.com/", xianyuItemID: "123") == nil)
    #expect(ListingProductLink("fleamarket://awesome_detail", xianyuItemID: "123") == nil)
    #expect(ListingProductLink("", xianyuItemID: "123") == nil)
}

@Test func listingEligibilitySharesBulkReservationAndModuleRules() throws {
    let fixture = try FlowFixture.load()
    let initial = try #require(fixture["initial"])
    let listedID = try #require(fixture["ids"]?["wywh"]?.stringValue)
    let heldID = try #require(fixture["ids"]?["frengers"]?.stringValue)
    let offID = try #require(fixture["ids"]?["meddle"]?.stringValue)
    let overseasID = try #require(fixture["ids"]?["spiderland"]?.stringValue)
    let settings = try JSONValue(data: Data("""
    {"reservations-v1":{"revision":1,"people":[{"orders":[{"items":[{"status":"found","recordId":"\(heldID)"}]}]}]}}
    """.utf8))
    let snapshot = try FlowFixture.snapshot(initial, settings: settings)
    let records = snapshot.records.map(Record.init)
    let available = ListingAvailability(records: records, snapshot: snapshot)
    let other = try #require(records.first { $0.status == .transit })
    let otherID = try #require(other.id)
    #expect(available[listedID] == .unlist)
    #expect(available[offID] == .list)
    #expect(available[overseasID] == .list)
    #expect(available[heldID] == nil)
    #expect(available[otherID] == nil)
    #expect(!ListingDetails(other).canEdit)
    #expect(!available.canList([offID, heldID]))
    #expect(available.canList([offID, overseasID]))

    let disabled = try JSONValue(data: Data(#"{"enabled":{"trading":false,"circulation":false}}"#.utf8))
    let noTrading = try FlowFixture.snapshot(initial, modules: disabled)
    #expect(ListingAvailability(records: records, snapshot: noTrading)[listedID] == nil)
    let collection = try JSONValue(data: Data(#"{"enabled":{"trading":true,"circulation":false}}"#.utf8))
    let noCirculation = try FlowFixture.snapshot(initial, modules: collection)
    #expect(ListingAvailability(records: records, snapshot: noCirculation)[overseasID] == .list)
}
