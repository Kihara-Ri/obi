// 逐字节比对 web/src/forms/{SaleForm,SaleCostsForm,ConfirmForm}.tsx 的服务端写契约。
import Foundation
import ObiCore
import ObiTrade
import Testing

@Test @MainActor func allWriteGeneratorsMatchAcceptedServerBytes() throws {
    let fixture = try TradeFixture()
    let snapshot = try fixture.snapshot()
    var names: Set<String> = []
    for entry in fixture.cases where entry["source"]?.stringValue == "app" {
        let name = try #require(entry["name"]?.stringValue)
        names.insert(name)
        let expectedPath = try #require(entry["path"]?.stringValue)
        let bytes = Data(try #require(entry["request"]?.stringValue).utf8)
        let body = try JSONValue(data: bytes)
        #expect(entry["result"]?["status"]?.intValue == 200, Comment(rawValue: name))
        let request: TradeRequest
        let target: TradeRequestTarget
        switch expectedPath {
        case "/api/sales":
            request = try saleRequest(body, name: name, snapshot: snapshot)
            target = .copies(try #require(body["ids"]?.arrayValues).compactMap(\.stringValue))
        case "/api/sale-update":
            let sale = Sale(try #require(entry["before"]))
            target = .sale(try #require(sale.id))
            let model = SaleCostsModel(sale: sale, title: "专辑")
            model.costs = fees(body)
            for (id, price) in prices(body) { model.setPrice(price, for: id) }
            request = try model.save()
            #expect(model.canEditPrices == (name == "bundle-prices"))
            #expect(request.summary == "修改费用 · 专辑")
        case "/api/sale-action":
            let sale = Sale(try #require(entry["before"]))
            target = .sale(try #require(sale.id))
            request = try confirmation(body, sale: sale)
        default:
            Issue.record("未知请求路径 \(expectedPath)")
            continue
        }
        #expect(request.path == expectedPath, Comment(rawValue: name))
        #expect(request.body == bytes, Comment(rawValue: name))
        #expect(TradeRequestTarget(path: request.path, body: request.body) == target, Comment(rawValue: name))
    }
    #expect(names == ["single", "receive", "completed-fees", "bundle", "bundle-prices", "private-single", "cancel",
                      "refund-sale", "refund-unshipped", "undo-unshipped", "refund-again", "return-sale",
                      "returned-blank-postage", "return-postage", "undo-returned", "returned-with-postage",
                      "clear-return-postage", "correct-return-postage", "private-delivery", "legacy-refund-sale",
                      "agent-fees", "late-kept", "undo-late-kept", "late-returned"])
}

@MainActor
private func saleRequest(_ body: JSONValue, name: String, snapshot: LedgerSnapshot) throws -> TradeRequest {
    let ids = try #require(body["ids"]?.arrayValues).compactMap(\.stringValue)
    let copies = try ids.map { id in
        try #require(snapshot.records.map(Record.init).first { $0.id == id })
    }
    let delivery = body["reservation"]?.stringValue.map { SaleDelivery(personID: $0, name: body["address"]?.stringValue ?? "") }
    let model = SaleFormModel(records: copies, snapshot: snapshot, today: try #require(body["date"]?.stringValue),
                              delivery: delivery)
    let channel = try #require(body["channel"]?.stringValue)
    model.selectChannel(channel)
    #expect(model.draft.currency.rawValue == body["currency"]?.stringValue)
    for (id, price) in prices(body) { model.setPrice(price, for: id) }
    model.draft.costs = fees(body)
    if channel == "私人" { model.draft.costs.fees = "5.00" }
    model.draft.address = try #require(body["address"]?.stringValue)
    model.draft.orderID = try #require(body["orderId"]?.stringValue)
    model.draft.note = try #require(body["note"]?.stringValue)
    if name == "bundle" {
        #expect(model.total == 3003)
        #expect(model.isBundle)
    }
    let result = try model.save()
    #expect(result.summary == (ids.count > 1 ? "合单 \(ids.count) 张" : "卖出 · \(copies[0].title!)"))
    return result
}

@MainActor
private func confirmation(_ body: JSONValue, sale: Sale) throws -> TradeRequest {
    let action = try #require(body["action"]?.stringValue.flatMap(SaleAction.init(rawValue:)))
    let model = SaleConfirmationModel(action: action, sale: sale, title: "专辑",
                                      today: body["date"]?.stringValue ?? "2026-12-11")
    #expect(model.canConfirm == (action != .refund))
    if let refund = body["refund"]?.stringValue {
        model.mode = body["unshipped"]?.boolValue == true ? .unshipped : body["returned"]?.boolValue == true ? .returned : .kept
        model.refund = refund
    }
    #expect(model.canConfirm)
    if let postage = body["returnPostage"]?.stringValue { model.returnPostage = postage }
    let result = try model.save()
    let summary = switch action {
    case .receive: "确认到账"
    case .refund: model.mode == .returned ? "确认退货" : "确认退款"
    default: action.title
    }
    #expect(result.summary == "\(summary) · 专辑")
    return result
}

private func prices(_ body: JSONValue) -> [String: String] {
    Dictionary(uniqueKeysWithValues: (body["prices"]?.objectMembers ?? []).compactMap { member in
        member.value.stringValue.map { (member.key, $0) }
    })
}

private func fees(_ body: JSONValue) -> SaleFees {
    SaleFees(fees: body["fees"]?.stringValue ?? "", postage: body["postage"]?.stringValue ?? "",
             packing: body["packing"]?.stringValue ?? "")
}
