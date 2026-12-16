// 核对 web/src/pages/{TransitPage,ShipmentDrawer,ShelfPage}.tsx 的派生读取和阻挡路由。
import Foundation
import ObiCore
import ObiFlow
import Testing

@Test func transitTotalsUseStoredSharesAndLegacyPackingDefaults() throws {
    let fixture = try FlowFixture.load()
    let initial = try #require(fixture["initial"])
    let ledger = try FlowFixture.snapshot(initial)
    let model = ShipmentReadModel(snapshot: ledger)
    let shipment = try #require(model.inTransit.first)
    #expect(model.defaultJoinID == shipment.id)
    #expect(model.cardActions(for: shipment) == [.arrive, .edit, .labels, .cancel])
    let unnumbered = Shipment(FlowFixture.replacing(shipment.json, "batch", with: .null))
    #expect(model.cardActions(for: unnumbered) == [.arrive, .edit, .cancel])
    #expect(model.summary.shipmentCount == 1)
    #expect(model.summary.copyCount == 3)
    #expect(model.summary.total == Money("106.15")?.decimal)
    #expect(model.copies(in: shipment).compactMap(\.item.fee?.original) == ["35.39", "35.38", "35.38"])
    #expect(model.copies(in: shipment).compactMap(\.item.feeOriginal?.original) == ["749.67", "749.67", "749.66"])
    #expect(model.copies(in: shipment).first?.totalOriginal == Money("749.67")?.decimal)
    #expect(model.averageTransitDays == 8)
    #expect(model.daysInTransit(shipment, today: "2026-08-21") == 1)
    #expect(model.daysInTransit(shipment, today: "2026-08-01") == 0)

    var later = FlowFixture.replacing(shipment.json, "id", with: .string("later"))
    later = FlowFixture.replacing(later, "createdAt", with: .string("2026-12-11T12:01:00"))
    later = FlowFixture.replacing(later, "packing", with: .string("5.01"))
    let second = try FlowFixture.snapshot(initial, shipments: [later, shipment.json])
    let ordered = ShipmentReadModel(snapshot: second)
    #expect(ordered.inTransit.map(\.id) == [shipment.id, "later"])
    #expect(ordered.summary.feeLabel == "运费+打包")
    #expect(ordered.summary.total == Money("217.31")?.decimal)
    #expect(ordered.defaultJoinID == nil)

    let legacy = JSONValue.object(shipment.json.objectMembers?.filter { $0.key != "packing" } ?? [])
    let legacyLedger = try FlowFixture.snapshot(initial, shipments: [legacy])
    #expect(ShipmentReadModel(snapshot: legacyLedger).summary.packing == 0)
    let unknown = FlowFixture.replacing(legacy, "cost", with: .null)
    let unknownLedger = try FlowFixture.snapshot(initial, shipments: [unknown])
    #expect(ShipmentReadModel(snapshot: unknownLedger).summary.total == nil)
}

@Test func recentSixDoesNotHideOlderLinkedShipmentAndStackCanReverse() throws {
    let fixture = try FlowFixture.load()
    let initial = try #require(fixture["initial"])
    let ledger = try FlowFixture.snapshot(initial)
    let model = ShipmentReadModel(snapshot: ledger)
    let old = try #require(model.recentlyArrived.first)
    let oldCopy = try #require(model.copies(in: old).first?.record)
    #expect(model.cardActions(for: old) == [.undoArrival])
    let more = (10...16).map { day in
        let row = FlowFixture.replacing(old.json, "id", with: .string("arrived-\(day)"))
        return FlowFixture.replacing(row, "arrivedDate", with: .string("2026-09-\(day)"))
    }
    let second = try FlowFixture.snapshot(initial, shipments: [old.json] + more)
    let projected = ShipmentReadModel(snapshot: second)
    #expect(projected.recentlyArrived.compactMap(\.id) == (11...16).reversed().map { "arrived-\($0)" })
    #expect(projected.shipment(for: oldCopy) == old)

    let modules = try JSONValue(data: Data(#"{"enabled":{"circulation":false}}"#.utf8))
    let disabled = try FlowFixture.snapshot(initial, modules: modules)
    #expect(ShipmentReadModel(snapshot: disabled).shipment(for: oldCopy) == nil)
    let cancelled = FlowFixture.replacing(old.json, "status", with: .string("cancelled"))
    let empty = try FlowFixture.snapshot(initial, shipments: [cancelled])
    #expect(ShipmentReadModel(snapshot: empty).shipment(for: oldCopy) == nil)

    let copies = model.copies(in: old)
    var stack = ShipmentStackState()
    #expect(!stack.expanded && stack.preview(in: copies + copies).count == 5)
    #expect(stack.remaining(in: copies + copies) == 3)
    stack.toggle()
    #expect(stack.expanded)
    stack.toggle()
    #expect(!stack.expanded && ShipmentStackState(expanded: true).expanded)
}

@Test func rollbackUsesServerMessageAndResolvesSaleAndRecordDestinations() throws {
    let fixture = try FlowFixture.load()
    let initial = try #require(fixture["initial"])
    let ledger = try FlowFixture.snapshot(initial)
    let response = try #require(fixture["cases"]?.arrayValues?.first { $0["name"]?.stringValue == "undo-arrive-blocked" })
    let shipmentID = try #require(response["request"]?["id"]?.stringValue)
    let body = try #require(response["result"]).encoded()
    let blocked = try RollbackBlockers(shipmentID: shipmentID, snapshot: ledger, rejectionBody: body)
    #expect(blocked.total == 4)
    #expect(blocked.serverMessage?.contains("《The Glow Pt. 2》（售出中）") == true)
    let glow = try #require(blocked.entries.first)
    #expect(blocked.entries.count == 1 && glow.record.id == fixture["ids"]?["glow"]?.stringValue)
    #expect(blocked.fixes.first?.hasPrefix("售出中") == true)
    let sale = try #require(ledger.sales.map(Sale.init).first { $0.status == "shipping" }?.id)
    #expect(glow.destination == .sale(sale))

    let modules = try JSONValue(data: Data(#"{"enabled":{"trading":false}}"#.utf8))
    let disabled = try FlowFixture.snapshot(initial, modules: modules)
    let recordID = try #require(glow.record.id)
    #expect(RollbackBlockers(shipmentID: shipmentID, snapshot: disabled).entries.first?.destination == .record(recordID))
    #expect(RollbackBlockers(shipmentID: "missing", snapshot: ledger, serverMessage: blocked.serverMessage).entries.isEmpty)
}

@Test func trashSearchUsesOnlyRemovedCopiesAndExactBatchLabel() throws {
    let fixture = try FlowFixture.load()
    let initial = try #require(fixture["initial"])
    let ledger = try FlowFixture.snapshot(initial)
    let original = TrashReadModel(snapshot: ledger)
    #expect(original.count == 1)
    #expect(original.results(query: "life 陳奕迅").first?.id == fixture["ids"]?["life-continues"]?.stringValue)
    #expect(original.results(query: "contnues").count == 1)
    #expect(original.results(query: "Pink Floyd").isEmpty)

    let natsukusa = try #require(fixture["ids"]?["natsukusa"]?.stringValue)
    let selected = ledger.records.map { row -> JSONValue in
        guard row["id"]?.stringValue == natsukusa else { return row }
        let trashed = FlowFixture.replacing(row, "status", with: .string("trash"))
        return FlowFixture.replacing(trashed, "label", with: .string("260926B-07"))
    }
    let updated = TrashReadModel(snapshot: try FlowFixture.snapshot(initial, records: selected))
    #expect(updated.results(query: "yorushika 夏草").first?.id == natsukusa)
    #expect(updated.results(query: "260926b07").map(\.id) == [natsukusa])
    #expect(updated.results(query: "260926b08").isEmpty)
    #expect(updated.record(id: natsukusa)?.status == .trash)
}

@Test func shipmentHeaderAmountsSplitOriginalAndConvertedLines() throws {
    let fixture = try FlowFixture.load()
    let model = ShipmentReadModel(snapshot: try FlowFixture.snapshot(try #require(fixture["initial"])))
    let shipment = try #require(model.inTransit.first)
    let info = ShipmentPresentation(shipment)
    let freight = info.freightLines
    #expect(info.freight == freight.converted.map { "\(freight.main)（\($0)）" } ?? freight.main)
    if shipment.currency == .jpy {
        #expect(freight.main.hasSuffix(" 円"))
        #expect(freight.converted?.hasPrefix("≈¥") == true)
    }
    #expect((info.packingLines == nil) == !info.hasPacking)

    // 样本三张原币分摊 749.67 / 749.67 / 749.66，人民币 35.39 / 35.38 / 35.38：取多数档并标为约数。
    let copies = model.copies(in: shipment)
    let share = try #require(info.perCopy(copies))
    #expect(share.approximate)
    #expect(share.lines.main == "750 円")
    #expect(share.lines.converted == "≈¥35.38")
    let single = try #require(info.perCopy(Array(copies.prefix(1))))
    #expect(!single.approximate)
    #expect(info.perCopy([]) == nil)
}
