// 加载 tools/ios_flow_fixtures.py 经 server/routes.py 生成的固定样本。
import Foundation
import ObiCore
import Testing

enum FlowFixture {
    static func load() throws -> JSONValue {
        let url = try #require(Bundle.module.url(forResource: "flow", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONValue(data: Data(contentsOf: url))
    }

    static func snapshot(
        _ initial: JSONValue, records: [JSONValue]? = nil, shipments: [JSONValue]? = nil,
        settings: JSONValue? = nil, modules: JSONValue? = nil
    ) throws -> LedgerSnapshot {
        let put: JSONValue = .object([
            .init("records", records.map(JSONValue.array) ?? initial["records"] ?? .array([])),
            .init("shipments", shipments.map(JSONValue.array) ?? initial["shipments"] ?? .array([])),
            .init("sales", initial["sales"] ?? .array([])),
        ])
        let drop = JSONValue.object(LedgerTable.allCases.map { .init($0.rawValue, .array([])) })
        let json = JSONValue.object([
            .init("cursor", .string("test")), .init("epoch", .string("test")),
            .init("version", .number("1")), .init("reset", .bool(true)),
            .init("put", put), .init("drop", drop), .init("audit", .array([])), .init("service", .object([])),
            .init("settings", settings ?? initial["settings"] ?? .object([])),
            .init("modules", modules ?? initial["modules"] ?? .object([])),
        ])
        var snapshot = LedgerSnapshot()
        try snapshot.apply(SyncChanges(json: json))
        return snapshot
    }

    static func replacing(_ json: JSONValue, _ key: String, with value: JSONValue) -> JSONValue {
        .object((json.objectMembers ?? []).filter { $0.key != key } + [.init(key, value)])
    }
}
