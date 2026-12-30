// 对照 web/src/pages/{ShelfPage,BulkBar}.tsx 验证可见选择、批量操作和预定。
import Foundation
import ObiCore
import ObiFlow
import Testing

@Test func selectionUsesCurrentResultsAndExcludesTransit() throws {
    let fixture = try FlowFixture.load()
    let ledger = try FlowFixture.snapshot(try #require(fixture["initial"]))
    let records = ledger.records.map(Record.init)
    let overseas = records.filter { $0.status == .overseas }
    let transit = try #require(records.first { $0.status == .transit })
    let first = try #require(overseas.first)
    let second = try #require(overseas.dropFirst().first)
    var selection = InventorySelection()
    selection.begin()
    selection.toggle(first)
    selection.toggle(transit)
    selection.toggle(second)
    #expect(selection.ids == [first.id, second.id].compactMap { $0 })
    #expect(selection.visibleIDs(in: [transit, second]) == [second.id].compactMap { $0 })
    selection.toggleAll(in: [second, transit])
    #expect(selection.ids == [first.id].compactMap { $0 })
    #expect(!selection.allSelected(in: [second]))
    selection.toggleAll(in: [second])
    selection.toggleAll(in: [])
    let ship = InventoryBulkAction.available(selection: selection, results: overseas, shelf: .overseas, snapshot: ledger)
    #expect(ship.first { $0.kind == .ship }?.ids == [first.id, second.id].compactMap { $0 })
    let filtered = Array(overseas.prefix(3)) + [transit]
    selection.toggleAll(in: filtered)
    #expect(selection.ids == overseas.prefix(3).compactMap(\.id))
    #expect(selection.allSelected(in: filtered))
    selection.toggle(first)
    #expect(!selection.allSelected(in: filtered))
    selection.exit()
    #expect(selection.ids.isEmpty && !selection.isSelecting)
}

@Test func bulkActionsFollowShelfModulesAndListingMembership() throws {
    let fixture = try FlowFixture.load()
    let initial = try #require(fixture["initial"])
    let ledger = try FlowFixture.snapshot(initial)
    let records = ledger.records.map(Record.init)
    func record(_ key: String) throws -> Record {
        try #require(records.first { $0.id == fixture["ids"]?[key]?.stringValue })
    }
    let listed = try record("wywh")
    let unlisted = try record("meddle")
    let held = try record("frengers")
    let overseas = try record("spiderland")
    let heldID = try #require(held.id)
    let settings = try JSONValue(data: Data("""
    {"reservations-v1":{"revision":1,"people":[{"id":"p1","name":"样本客户","orders":[{"items":[{"status":"found","recordId":"\(heldID)"}]}]}]}}
    """.utf8))
    let reserved = try FlowFixture.snapshot(initial, settings: settings)
    var selection = InventorySelection()
    for record in [listed, held, unlisted, overseas] { selection.toggle(record) }

    let domestic = InventoryBulkAction.available(selection: selection, results: records, shelf: .domestic, snapshot: reserved)
    #expect(domestic.map(\.kind) == [.deliver(personID: "p1"), .sell, .list, .unlist, .toOverseas, .moveToTrash])
    #expect(domestic.map(\.primary) == [true, false, false, false, false, false])
    #expect(domestic.map(\.label).prefix(4) == ["交付 1 张", "售出 2 张", "上架 1 张", "下架 1 张"])
    #expect(domestic.first { $0.kind == .list }?.ids == [unlisted.id].compactMap { $0 })
    #expect(domestic.first { $0.kind == .unlist }?.ids == [listed.id].compactMap { $0 })
    #expect(domestic.first?.ids == [heldID])
    #expect(domestic.first { $0.kind == .sell }?.ids == [listed, unlisted].compactMap(\.id))

    var own = InventorySelection()
    own.toggle(held)
    let delivery = InventoryBulkAction.available(selection: own, results: records, shelf: .domestic, snapshot: reserved)
    #expect(delivery.map(\.kind) == [.deliver(personID: "p1"), .toOverseas, .moveToTrash])

    let listedID = try #require(listed.id)
    let two = try FlowFixture.snapshot(initial, settings: JSONValue(data: Data("""
    {"reservations-v1":{"revision":1,"people":[
      {"id":"p1","name":"甲","orders":[{"items":[{"status":"found","recordId":"\(heldID)"}]}]},
      {"id":"p2","name":"乙","orders":[{"items":[{"status":"found","recordId":"\(listedID)"}]}]}]}}
    """.utf8)))
    let split = InventoryBulkAction.available(selection: selection, results: records, shelf: .domestic, snapshot: two)
    #expect(split.map(\.label).prefix(3) == ["交付 乙 1 张", "交付 甲 1 张", "售出 1 张"])
    #expect(split.filter(\.primary).count == 1)

    let abroad = InventoryBulkAction.available(selection: selection, results: records, shelf: .overseas, snapshot: ledger)
    #expect(abroad.map(\.kind) == [.ship, .joinShipment, .list, .moveToTrash])
    #expect(abroad.allSatisfy { $0.ids == [overseas.id].compactMap { $0 } })
    let emptyLedger = try FlowFixture.snapshot(initial, shipments: [])
    let empty = InventoryBulkAction.available(selection: .init(), results: records, shelf: .overseas, snapshot: emptyLedger)
    #expect(empty.map(\.kind) == [.ship, .list, .moveToTrash])
    #expect(empty.allSatisfy { $0.disabledReason == "请先选择专辑" })

    let modules = try JSONValue(data: Data(#"{"enabled":{"circulation":false,"trading":false}}"#.utf8))
    let disabled = try FlowFixture.snapshot(initial, modules: modules)
    let collection = InventoryBulkAction.available(selection: selection, results: records, shelf: .domestic, snapshot: disabled)
    #expect(collection.map(\.kind) == [.moveToTrash])
    #expect(collection.first?.ids == [listed, held, unlisted, overseas].compactMap(\.id))
}

@Test func detailFlowOnlyOffersMovementAndRemovalForStock() throws {
    let fixture = try FlowFixture.load()
    let ledger = try FlowFixture.snapshot(try #require(fixture["initial"]))
    let records = ledger.records.map(Record.init)
    for record in records {
        let options = InventoryRecordFlow(record: record, circulation: true)
        #expect(InventoryRecordFlow(record: record, circulation: false).moveDestination == nil)
        switch record.status {
        case .overseas: #expect(options.moveDestination == .domestic && options.canMoveToTrash)
        case .domestic: #expect(options.moveDestination == .overseas && options.canMoveToTrash)
        default: #expect(options.moveDestination == nil && !options.canMoveToTrash)
        }
    }
}

@Test func groupedSelectionChoosesQuantityAndPreservesOtherMembers() {
    var selection=InventorySelection()
    selection.begin()
    selection.setQuantity(1,in:["outside"])
    selection.setQuantity(8,in:(1...10).map { "lot-\($0)" })
    #expect(selection.ids.count==9)
    #expect(selection.ids.first=="outside")
    selection.setQuantity(2,in:(1...10).map { "lot-\($0)" })
    #expect(selection.ids==["outside","lot-1","lot-2"])
    selection.setQuantity(20,in:(1...10).map { "lot-\($0)" })
    #expect(Set(selection.ids).count==11)
    selection.setQuantity(0,in:(1...10).map { "lot-\($0)" })
    #expect(selection.ids==["outside"])
}
