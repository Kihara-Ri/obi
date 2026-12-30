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

@MainActor @Test func creationPreviewSplitsFreightAcrossCopies() throws {
    let model = ShipFormModel(ids: ["a", "b"], draft: .init(date: "2026-09-26", currency: .cny))
    #expect(model.creationPreview.title == "2 张 · 运费 待填")
    #expect(model.creationPreview.detail == "待费用确定后按张数分摊。")
    model.draft.cost = "80"
    #expect(model.creationPreview.title == "2 张 · 运费 ¥80.00")
    #expect(model.creationPreview.detail.contains("运费均摊到每张成本：+¥40.00"))
    model.draft.packing = "10"
    #expect(model.creationPreview.title == "2 张 · 运输合计 ¥90.00")
    #expect(model.creationPreview.detail.contains("运费与打包费均摊到每张成本：+¥45.00"))
    model.draft.cost = "0"
    model.draft.packing = "0"
    #expect(model.creationPreview.detail == "未填运费则不增加成本。")
    model.draft.switchCurrency(to: .jpy)
    model.draft.cost = "2300"
    #expect(model.creationPreview.title == "2 张 · 运费 2300 円")
}

@MainActor @Test func joiningAndEditingKeepTheShipmentTotal() throws {
    let shipment = Shipment(try JSONValue(data: Data("""
    {"id":"h","method":"EMS","currency":"CNY","date":"2026-09-26","status":"transit",
     "cost":"110.00","packing":"10.00","items":[{"recordId":"a"},{"recordId":"b"}]}
    """.utf8)))
    let info = ShipmentPresentation(shipment)
    #expect(info.joinDetail.hasSuffix("2 张 · 运输合计 ¥120.00"))
    #expect(info.joinAllocation(adding: 1) == "运费与打包费总额不变，重新平摊：每张 ¥60.00 → ¥40.00。")
    let edit = ShipmentEditModel(shipment: shipment)
    #expect(edit.allocationLine.contains("当前每张 ¥60.00"))
    edit.toggleRemove(id: "a")
    #expect(edit.allocationLine == "运输费用总额不变，重新平摊：每张 ¥60.00 → ¥120.00，保存后各张成本随之调整。")
    let pending = ShipmentPresentation(Shipment(try JSONValue(data: Data(#"{"id":"p","date":"2099-01-01","ratePending":true}"#.utf8))))
    #expect(pending.joinAllocation(adding: 1) == "折算后按张数均摊到成本。")
}

@MainActor @Test func groupedPackageMembersKeepPhysicalIDsAndCosts() throws {
    let model=ShipmentEditModel(shipment: Shipment(try JSONValue(data: Data("""
    {"id":"s","method":"EMS","currency":"CNY","date":"2026-09-26","status":"transit","cost":"100",
     "items":[{"recordId":"a"},{"recordId":"b"},{"recordId":"c"}]}
    """.utf8))))
    model.setKeptQuantity(1,members:["a","b","c"])
    #expect(model.removed==["a","b"])
    #expect(model.count==1)
    let copies=try (1...5).map { i in Record(try JSONValue(data:Data("""
    {"id":"copy-\(i)","status":"overseas"}
    """.utf8))) }
    model.setAddedQuantity(4,records:copies)
    #expect(model.count==5)
    model.setAddedQuantity(2,records:copies)
    #expect(model.added==["copy-1","copy-2"])
    #expect(model.count==3)
    let data=try JSONValue(data:model.save().body)
    #expect(data["add"]?.arrayValues?.compactMap(\.stringValue)==["copy-1","copy-2"])
    #expect(data["remove"]?.arrayValues?.compactMap(\.stringValue)==["a","b"])
    #expect(data["cost"]==nil)
}
