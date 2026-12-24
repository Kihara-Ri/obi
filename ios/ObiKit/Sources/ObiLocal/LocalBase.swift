// 断开服务器那一刻的样子，用来在重新连接时认出两边都改过的资料。
import CryptoKit
import Foundation
import ObiCore

enum LocalBase {
    /// 编号到内容指纹。副本只看版本号，其余看去掉派生字段后的内容。
    static func fingerprint(_ server: SyncChanges) -> [String: String] {
        fingerprint(records: server.put[.records] ?? [], sales: server.put[.sales] ?? [],
                    shipments: server.put[.shipments] ?? [], settings: server.settings)
    }

    static func fingerprint(records: [JSONValue], sales: [JSONValue], shipments: [JSONValue], settings: JSONValue) -> [String: String] {
        var marks: [String: String] = [:]
        func mark(_ kind: String, _ row: JSONValue, _ value: String) {
            if let id = row["id"]?.stringValue { marks[kind + ":" + id] = value }
        }
        for row in records { mark("record", row, row["revision"]?.numberText ?? "") }
        for row in sales { mark("sale", row, digest(LocalSeed.sale(row).json)) }
        for row in shipments { mark("shipment", row, digest(row)) }
        for group in settings[SettingRules.showcaseKey]?["groups"]?.arrayValues ?? [] { mark("group", group, digest(group)) }
        for item in settings[ReservationRules.key]?["mine"]?.arrayValues ?? [] { mark("item", item, digest(item)) }
        for person in settings[ReservationRules.key]?["people"]?.arrayValues ?? [] {
            mark("person", person, digest(LocalRow(person)?.without("orders")))
            mark("tree", person, digest(person))
            for order in person["orders"]?.arrayValues ?? [] {
                mark("order", order, digest(LocalRow(order)?.without("items")))
                mark("tree", order, digest(order))
                for item in order["items"]?.arrayValues ?? [] { mark("item", item, digest(item)) }
            }
        }
        return marks
    }

    static func changed(from base: JSONValue, to server: [String: String]) -> [String] {
        base["marks"]?.objectMembers?.filter { $0.value.stringValue != server[$0.key] }.map(\.key) ?? []
    }

    static func modules(_ value: JSONValue) -> JSONValue {
        .array([value["enabled"].map { LocalRow($0)?.sorted ?? $0 } ?? .null, value["startPage"] ?? .null])
    }

    /// 这项操作会覆盖哪些资料。只追加内容的操作不在内，服务器自会核对。
    static func touched(path: String, body: JSONValue) -> [String] {
        func ids(_ kind: String, _ values: JSONValue?...) -> [String] { values.compactMap { $0?.stringValue }.map { kind + ":" + $0 } }
        switch path {
        case "/api/records", "/api/records/metadata", "/api/records/correction": return ids("record", body["id"])
        case "/api/listing/details": return (body["entries"]?.arrayValues ?? []).flatMap { ids("record", $0["id"]) }
        case "/api/sale-update", "/api/sale-action":
            return ids("sale", body["id"]) + (body["ids"]?.arrayValues ?? []).flatMap { ids("sale", $0) }
        case "/api/sales": return (body["shipWith"]?.arrayValues ?? []).flatMap { ids("sale", $0) }
        case "/api/shipment-update", "/api/shipment-action": return ids("shipment", body["id"])
        case "/api/showcase/groups": return ids("group", body["id"])
        case "/api/reservations":
            switch body["action"]?.stringValue {
            case "save_person": return ids("person", body["person"]?["id"])
            case "delete_person": return ids("tree", body["personId"])
            case "save_order": return ids("order", body["order"]?["id"])
            case "delete_order": return ids("tree", body["orderId"])
            case "save_item": return ids("item", body["item"]?["id"])
            default: return ids("item", body["itemId"])
            }
        default: return []
        }
    }

    private static func digest(_ value: JSONValue?) -> String {
        guard let value, let data = try? canonical(value).encoded() else { return "" }
        return SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// 对象成员顺序不影响比较。
    private static func canonical(_ value: JSONValue) -> JSONValue {
        switch value {
        case .array(let items): .array(items.map(canonical))
        case .object(let members): .object(members.sorted { $0.key < $1.key }.map { JSONMember($0.key, canonical($0.value)) })
        default: value
        }
    }
}

extension LocalRow {
    func without(_ keys: String...) -> JSONValue { .object(members.filter { !keys.contains($0.key) }) }
    var sorted: JSONValue { .object(members.sorted { $0.key < $1.key }) }
}

enum LocalSummary {
    /// 待处理列表里显示的操作名称。
    static func text(path: String, body: Data) -> String {
        guard let json = try? JSONValue(data: body) else { return "离线操作" }
        let first = json["items"]?[0] ?? json, title = first["title"]?.stringValue ?? ""
        let names = ["/api/records": json["id"] == nil ? "新增专辑" : "修改买入信息", "/api/records/metadata": "编辑专辑",
                     "/api/records/correction": "更正副本资料", "/api/bulk": "库存操作", "/api/listing/details": "上架资料",
                     "/api/sales": "记录售出", "/api/sale-update": "修改销售费用", "/api/sale-action": "处理交易",
                     "/api/shipments": "打包运输", "/api/shipment-update": "修改运输", "/api/shipment-action": "处理包裹",
                     "/api/reservations": "委托", "/api/album-favorites": "我喜欢", "/api/showcase/groups": "展示组",
                     "/api/purchase-drafts/discard": "丢弃买入草稿", "/api/modules": "功能模块"]
        return "离线 · " + (names[path] ?? "操作") + (title.isEmpty ? "" : " · " + title)
    }
}
