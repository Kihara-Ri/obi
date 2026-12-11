// 加载 tools/ios_trade_fixtures.py 经 server/routes.py 生成的销售单契约。
import Foundation
import ObiCore
import Testing

struct TradeFixture {
    let json: JSONValue
    var cases: [JSONValue] { json["cases"]?.arrayValues ?? [] }
    var quote: JSONValue? { json["quote"] }

    init() throws {
        let url = try #require(Bundle.module.url(forResource: "transactions", withExtension: "json", subdirectory: "Fixtures"))
        json = try JSONValue(data: Data(contentsOf: url))
    }

    func id(_ key: String) throws -> String {
        try #require(json["keys"]?[key]?.stringValue)
    }

    func sale(after name: String) throws -> Sale {
        Sale(try #require(cases.first { $0["name"]?.stringValue == name }?["after"]))
    }

    func snapshot(_ phase: String = "final", acquisition: Bool? = nil, trading: Bool? = nil) throws -> LedgerSnapshot {
        let state = try #require(json["snapshots"]?[phase])
        let original = try #require(state["modules"])
        let modules = if acquisition == nil && trading == nil {
            original
        } else {
            JSONValue.object([JSONMember("enabled", .object([
                JSONMember("acquisition", .bool(acquisition ?? true)),
                JSONMember("trading", .bool(trading ?? true)),
            ]))])
        }
        return try Self.snapshot(records: state["records"]?.arrayValues ?? [], sales: state["sales"]?.arrayValues ?? [],
                                 modules: modules)
    }

    static func snapshot(records: [JSONValue], sales: [JSONValue], modules: JSONValue) throws -> LedgerSnapshot {
        let changes = try SyncChanges(json: .object([
            JSONMember("cursor", .string("fixture")), JSONMember("epoch", .string("fixture")),
            JSONMember("version", .number("1")), JSONMember("reset", .bool(true)),
            JSONMember("settings", .object([])), JSONMember("modules", modules),
            JSONMember("audit", .array([])), JSONMember("service", .object([])),
            JSONMember("put", .object([JSONMember("records", .array(records)), JSONMember("sales", .array(sales)),
                                       JSONMember("shipments", .array([]))])),
            JSONMember("drop", .object([JSONMember("records", .array([])), JSONMember("sales", .array([])),
                                        JSONMember("shipments", .array([]))])),
        ]))
        var snapshot = LedgerSnapshot()
        try snapshot.apply(changes)
        return snapshot
    }
}

func decimal(_ text: String) -> Decimal { Money(text)!.decimal }

func replacing(_ json: JSONValue, field: String, with value: JSONValue) -> JSONValue {
    .object((json.objectMembers ?? []).filter { $0.key != field } + [JSONMember(field, value)])
}
