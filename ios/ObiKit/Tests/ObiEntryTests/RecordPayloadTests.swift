// 对照 web/src/forms/record/buildPayload.ts 的无 base 发送正文。
import Foundation
import ObiCore
@testable import ObiEntry
import Testing

@Test func newPayloadPreservesEveryFormFieldAndNormalizesOnlyAtTheWriteBoundary() throws {
    let modules = EntryModules(acquisition: true, circulation: true)
    var draft = RecordDraft()
    draft.title = "示例专辑"
    draft.artist = "示例艺人"
    draft.price = "1250.50"
    draft.currency = .jpy
    draft.date = "2026-12-11"
    draft.location = "示例店"
    draft.buyPostage = "498.4"
    draft.coupon = "99.5"
    draft.fees = "4.38"
    draft.version = "Single Jacket"
    draft.packaging = try rawJSON(#"{"photos":{"back":2,"front":1,"disc":0},"photoRegions":{"front":[0,1],"back":[1,0]},"other":true}"#)
    draft.pressing = "外版"
    draft.note = "这张副本"
    draft.noteAlbum = "共享备注"
    draft.storage = "示例柜"
    draft.status = "domestic"
    draft.releaseInfo = try rawJSON(#"{"country":"GB","discogsReleaseId":"1","format":"12\" Vinyl","exotic":0.12345678901234567890123}"#)
    draft.vinyl = textFields(["color": " 红 ", "size": "12", "speed": "", "mediaGrade": "NM"])
    draft.cover = "/api/cover/example.jpg"
    draft.coverSource = textFields(["provider": "Discogs"])
    let photos: [EntryPhoto] = [
        .init(state: .ready(Data([0xff, 0xd8, 0xff]))), .init(state: .failed("图片解码失败")), .init(state: .ready(Data([0x01]))),
    ]
    let body = try RecordPayload.newRecord(draft: draft, photos: photos, modules: modules)
    #expect(body == (try RecordPayload.newRecord(draft: draft, photos: photos, modules: modules)))
    let wire = try JSONValue(data: body)
    let keys = try #require(wire.objectMembers?.map(\.key))
    #expect(keys == keys.sorted())
    let expected = ["title": "示例专辑", "artist": "示例艺人", "price": "1251", "currency": "JPY", "date": "2026-12-11",
                    "location": "示例店", "buyPostage": "498", "coupon": "100", "fees": "4.38", "actual": "",
                    "version": "Single Jacket", "pressing": "外版", "obi": "无侧标", "note": "这张副本",
                    "noteAlbum": "共享备注", "storage": "示例柜", "status": "domestic", "cover": "/api/cover/example.jpg"]
    for (key, value) in expected { #expect(wire[key] == .string(value), Comment(rawValue: key)) }
    #expect(wire["cost"] == nil && wire["rate"] == nil && wire["id"] == nil)
    #expect(wire["photos"]?.arrayValues?.compactMap(\.stringValue) == ["data:image/jpeg;base64,/9j/", "data:image/jpeg;base64,AQ=="])
    #expect(wire["packaging"]?["photos"]?["back"]?.intValue == 1)
    #expect(wire["packaging"]?["photos"]?["front"] == nil)
    #expect(wire["packaging"]?["photos"]?["disc"]?.intValue == 0)
    #expect(wire["packaging"]?["photoRegions"]?["front"] == nil)
    #expect(wire["packaging"]?["photoRegions"]?["back"] == draft.packaging?["photoRegions"]?["back"])
    #expect(wire["packaging"]?["other"] == .bool(true))
    #expect(wire["releaseInfo"]?["exotic"] == draft.releaseInfo["exotic"])
    #expect(wire["coverSource"] == draft.coverSource)
    #expect(wire["vinyl"] == textFields(["color": "红", "mediaGrade": "NM", "size": "12"]))
}

@Test func payloadMissingPurchaseFieldsNeverBecomeZeroAndCDStripsVinyl() throws {
    var draft = RecordDraft()
    draft.price = "12.67"
    draft.currency = .cny
    draft.date = "2026-12-11"
    draft.location = "示例店"
    draft.buyPostage = "2.50"
    draft.coupon = "1.10"
    draft.fees = "6.07"
    draft.releaseInfo = textFields(["format": "CD"])
    draft.vinyl = textFields(["size": "12"])
    let off = try JSONValue(data: RecordPayload.newRecord(draft: draft, photos: [], modules: .init(acquisition: false, circulation: false)))
    for (key, value) in ["price":"", "date":"", "location":"", "currency":"CNY", "fees":"0",
                         "buyPostage":"0", "coupon":"0", "actual":"", "status":"domestic"] {
        #expect(off[key] == .string(value))
    }
    #expect(off["vinyl"] == .null && off["packaging"] == .null)
    #expect(off["photos"] == .array([]))
    let on = EntryModules(acquisition: true, circulation: true)
    let cny = try JSONValue(data: RecordPayload.newRecord(draft: draft, photos: [], modules: on))
    #expect(cny["price"] == .string("12.67") && cny["buyPostage"] == .string("2.50") && cny["coupon"] == .string("1.10"))
    draft.currency = .jpy
    draft.price = ""
    let jpy = try JSONValue(data: RecordPayload.newRecord(draft: draft, photos: [], modules: on))
    #expect(jpy["price"] == .string("") && jpy["status"] == .string("overseas"))
    #expect(roundedYen("-1.5") == "-1")
    #expect(roundedYen("0") == "0")
    #expect(roundedYen(" ") == " ")
    #expect(throws: RecordEntryError.incomplete([.photos])) {
        try RecordPayload.newRecord(draft: draft, photos: [.init(state: .processing)], modules: on)
    }
    let oversized = Array(repeating: EntryPhoto(state: .ready(Data(count: 8 * 1024 * 1024))), count: 5)
    #expect(throws: RecordEntryError.bodyTooLarge) {
        try RecordPayload.newRecord(draft: draft, photos: oversized, modules: on)
    }
}
