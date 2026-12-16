// 核对 web/src/forms/{ShipForm,ShipmentEditForm,shipShared,form-feedback}.tsx 的表单规则。
import Foundation
import ObiCore
import ObiFlow
import Testing

@MainActor @Test func validatesFieldsAndKeepsLocalDateAndCurrencyRules() throws {
    let now = try Date.ISO8601FormatStyle().parse("2026-12-10T18:00:00Z")
    let zone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    #expect(FlowDay.today(now: now, timeZone: zone) == "2026-12-11")
    let model = ShipFormModel(ids: ["sample"], draft: .init(date: "2026-09-26", currency: .cny))
    #expect(throws: FlowValidationError.self) { try model.save() }
    model.draft.cost = "-0.1"
    #expect(throws: FlowValidationError.self) { try model.save() }
    model.draft.cost = "12.345"
    #expect(throws: FlowValidationError.self) { try model.save() }
    model.draft.cost = "1144.50"
    model.draft.packing = "12.49"
    model.draft.switchCurrency(to: .jpy)
    #expect(model.draft.cost == "1145")
    #expect(model.draft.packing == "12")
    model.draft.setAmount("001145.55", field: .cost)
    #expect(model.draft.cost == "1145")
    model.draft.setAmount("", field: .packing)
    #expect(model.draft.packing == "0")
    #expect(model.rateDate == "2026-09-26")
    #expect(try model.save().summary == "打包运输")
}

@MainActor @Test func editBlocksEmptyPackageAndCanRestoreOriginalFields() throws {
    let fixture = try FlowFixture.load()
    let snapshot = try FlowFixture.snapshot(try #require(fixture["initial"]))
    let read = ShipmentReadModel(snapshot: snapshot)
    let model = ShipmentEditModel(shipment: try #require(read.inTransit.first))
    #expect(!model.isEdited)
    #expect(!model.canSubmit)
    model.draft.note += "。"
    #expect(model.canSubmit)
    model.draft = model.original
    #expect(!model.isEdited)
    for item in model.shipment.items ?? [] { model.toggleRemove(id: try #require(item.recordId)) }
    #expect(model.count == 0)
    #expect(!model.canSubmit)
    #expect(throws: FlowValidationError.self) { try model.save() }

    let records = snapshot.records.map(Record.init)
    let candidates = model.candidates(in: records)
    #expect(candidates.allSatisfy { $0.status == .overseas })
    model.toggleAdd(try #require(candidates.first))
    #expect(model.count == 1 && model.canSubmit)
    #expect(!model.reprices && model.rateDate == nil)
    model.draft.date = "2026-09-01"
    #expect(model.reprices && model.rateDate == "2026-09-01")

    let arrived = ShipmentEditModel(shipment: try #require(read.recentlyArrived.first))
    #expect(ShipmentMethod.options(current: arrived.draft.method).last?.value == "国际小包")
    arrived.toggleAdd(try #require(candidates.first))
    arrived.toggleRemove(id: try #require(arrived.shipment.items?.first?.recordId))
    #expect(arrived.added.isEmpty && arrived.removed.isEmpty && !arrived.canEditMembers)
}

@MainActor @Test func pendingShipmentKeepsYenAndDefersShares() throws {
    let shipment = Shipment(try JSONValue(data: Data("""
    {"id":"plan","currency":"JPY","date":"2099-01-01","ratePending":true,
     "cost":null,"packing":null,"costOriginal":"2250.00","packingOriginal":"100.00"}
    """.utf8)))
    let info = ShipmentPresentation(shipment)
    #expect(info.freightLines.converted == "待折算")
    #expect(info.packingLines?.converted == "待折算")
    let model = ShipmentEditModel(shipment: shipment)
    #expect(model.draft.cost == "2250")
    #expect(model.rateLine(online: true)?.contains("自动折算") == true)
}

@MainActor @Test func dutyAndPackingHaveIndependentCurrencies() throws {
    let shipment = Shipment(try JSONValue(data: Data("""
    {"id":"mixed","method":"EMS","currency":"JPY","date":"2026-09-26","status":"transit",
     "cost":"112.50","costOriginal":"2250.00","packingCurrency":"CNY","packing":"5.10",
     "duty":"30.01","dutyCurrency":"CNY","items":[{"recordId":"one"}]}
    """.utf8)))
    let model = ShipmentEditModel(shipment: shipment)
    #expect(model.draft.duty == "30.01")
    #expect(model.draft.packingCurrency == .cny)
    #expect(ShipmentPresentation(shipment).dutyLines?.main == "¥30.01")
    #expect(model.rateLine(online: true)?.contains("147.61") == true)
    model.draft.duty = "0"
    let cleared = try JSONValue(data: model.save().body)
    #expect(cleared["duty"]?.stringValue == "0")
    model.draft.dutyCurrency = .jpy
    model.draft.setAmount("333", field: .duty)
    #expect(model.rateDate == "2026-09-26")
    _ = try model.save()
}
