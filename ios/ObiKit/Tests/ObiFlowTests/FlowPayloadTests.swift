// 对照网页流转表单和 server/routes.py 实际接受或拒绝的请求。
import Foundation
import ObiCore
import ObiFlow
import Testing

private let names = [
    "create-jpy", "create-cny", "join", "edit-date-jpy", "edit-metadata", "edit-add",
    "edit-remove", "edit-combined", "arrive", "undo-arrive", "undo-arrive-blocked", "cancel",
    "to-domestic", "undo-to-domestic", "to-overseas-one", "undo-to-overseas-one",
    "to-overseas-many", "undo-to-overseas-many", "undo-to-overseas-stale",
    "delete-one", "delete-many", "restore",
]

@MainActor @Test(arguments: names)
func flowMatchesServerRequestBytes(_ name: String) throws {
    let fixture = try FlowFixture.load()
    let item = try #require(fixture["cases"]?.arrayValues?.first { $0["name"]?.stringValue == name })
    let request = try #require(item["request"])
    let ids = strings(in: request["ids"])
    let id = request["id"]?.stringValue ?? ""
    let first = ids.first ?? ""
    let date = request["date"]?.stringValue ?? ""
    let actual: FlowRequest
    switch name {
    case "create-jpy":
        let draft = ShipmentDraft(date: "2026-09-26", cost: "1145", packing: "75", note: "示例运费/打包费")
        actual = try ShipFormModel(ids: ids, draft: draft).save()
    case "create-cny":
        let draft = ShipmentDraft(method: "国际航空信函", date: "2026-09-26", currency: .cny, cost: "0", packing: "")
        actual = try ShipFormModel(ids: ids, draft: draft).save()
    case "join": actual = try FlowPayload.joinShipment(id: id, add: strings(in: request["add"]))
    case "edit-date-jpy", "edit-metadata", "edit-add", "edit-remove", "edit-combined":
        let model = ShipmentEditModel(shipment: Shipment(try #require(item["previous"])))
        if name == "edit-date-jpy" { model.draft.date = "2026-09-01" }
        if name == "edit-metadata" {
            model.draft.method = "国际小包 · 航空"
            model.draft.note = "示例改运输方式"
        }
        if name == "edit-combined" {
            model.draft.switchCurrency(to: .cny)
            model.draft.cost = "60.01"
            model.draft.packing = "5.01"
        }
        let records = try #require(fixture["initial"]?["records"]?.arrayValues).map(Record.init)
        for id in strings(in: request["add"]) {
            model.toggleAdd(try #require(records.first { $0.id == id }))
        }
        for id in strings(in: request["remove"]) { model.toggleRemove(id: id) }
        actual = try model.save()
    case "arrive": actual = try FlowPayload.arrive(id: id, date: date)
    case "undo-arrive", "undo-arrive-blocked": actual = try FlowPayload.undoArrival(id: id)
    case "cancel": actual = try FlowPayload.cancelShipment(id: id)
    case "to-domestic": actual = try FlowPayload.toDomestic(id: first)
    case "undo-to-domestic": actual = try FlowPayload.undoToDomestic(id: first)
    case "to-overseas-one", "to-overseas-many": actual = try FlowPayload.toOverseas(ids: ids)
    case "undo-to-overseas-one", "undo-to-overseas-many", "undo-to-overseas-stale":
        actual = try FlowPayload.undoToOverseas(ids: ids)
    case "delete-one", "delete-many": actual = try FlowPayload.moveToTrash(ids: ids)
    case "restore": actual = try FlowPayload.restore(id: first)
    default: Issue.record("未知流转契约 \(name)"); return
    }
    let expected = try JSONSerialization.data(
        withJSONObject: JSONSerialization.jsonObject(with: request.encoded()), options: [.sortedKeys]
    )
    #expect(actual.path == item["path"]?.stringValue)
    #expect(actual.body == expected)
    let sent = try #require(item["bodyUTF8"]?.stringValue)
    #expect(actual.body == Data(sent.utf8))
    #expect(!actual.summary.isEmpty && !actual.summary.contains("¥"))
    let rejected = ["undo-arrive-blocked", "undo-to-overseas-stale"].contains(name)
    #expect(item["status"]?.intValue == (rejected ? 400 : 200))
    #expect((item["result"]?["error"] != nil) == rejected)
}

private func strings(in value: JSONValue?) -> [String] { value?.arrayValues?.compactMap(\.stringValue) ?? [] }

@Test func emptySelectionAndInvalidArrivalCannotProduceRequests() {
    #expect(throws: FlowValidationError.self) { try FlowPayload.moveToTrash(ids: []) }
    #expect(throws: FlowValidationError.self) { try FlowPayload.joinShipment(id: "sample", add: []) }
    #expect(throws: FlowValidationError.self) { try FlowPayload.arrive(id: "sample", date: "2026-02-29") }
}
